require "../../spec_helper"

# The output-tool retries (upstream `run/mod.rs`): a text answer where a
# structured one was asked for, and a call missing a required field, both
# consume one output retry and add the pinned corrective message; a
# schema-compatible JSON text answer is accepted without a tool call.
private OUTPUT_SCHEMA = JSON.parse(
  %({"type":"object","properties":{"city":{"type":"string"},"temp":{"type":"number"}},"required":["city","temp"]}))

private def output_retry_run(retries : Int32 = 1) : Crig::AgentRun
  Crig::AgentRun.new(Crig::Completion::Message.user("weather in Denver"))
    .max_turns(3)
    .with_output_tool_name("final_result")
    .with_output_validation(OUTPUT_SCHEMA, retries)
end

private def output_retry_expect_call_model(run : Crig::AgentRun) : Crig::AgentRunStep
  step = run.next_step
  raise "expected CallModel, got #{step.kind}" unless step.call_model?
  step
end

private def output_retry_expect_done(run : Crig::AgentRun) : Crig::PromptResponse
  step = run.next_step
  raise "expected Done, got #{step.kind}" unless step.done?
  step.response.not_nil!
end

# The tool-result and text content of the last message the run added.
private def output_retry_last_message(run : Crig::AgentRun) : Crig::Completion::Message
  run.full_history.last
end

describe "output tool retries" do
  it "reprompts a call that lacked a required field with a tool result" do
    run = output_retry_run
    output_retry_expect_call_model(run)

    outcome = run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call("call_1", "final_result", JSON.parse(%({"temp":72})))),
      executable_tool_names: ["final_result"],
      allowed_tool_names: ["final_result"],
    ))
    outcome.kind.turn_retried?.should be_true

    corrective = output_retry_last_message(run)
    corrective.role.user?.should be_true
    result = corrective.content.first.as(Crig::Completion::UserContent).tool_result.not_nil!
    result.name.should eq("final_result")
    result.error?.should be_true
    result.content.first.text.not_nil!.text.should eq(
      Crig::StructuredOutput.reprompt_missing_fields("final_result", ["city"]))

    # The retried call carries every required field, so the run finalizes with
    # the call's arguments as the output.
    output_retry_expect_call_model(run)
    outcome = run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call("call_2", "final_result", JSON.parse(%({"city":"Denver","temp":72})))),
      executable_tool_names: ["final_result"],
      allowed_tool_names: ["final_result"],
    ))
    outcome.kind.continue?.should be_true
    output_retry_expect_done(run).output.should eq(%({"city":"Denver","temp":72}))
  end

  it "reprompts a text answer that is not the schema's JSON" do
    run = output_retry_run
    output_retry_expect_call_model(run)

    outcome = run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("It is 72 in Denver.")),
    ))
    outcome.kind.turn_retried?.should be_true
    corrective = output_retry_last_message(run)
    corrective.role.user?.should be_true
    corrective.content.first.as(Crig::Completion::UserContent).text.not_nil!.text
      .should eq(Crig::StructuredOutput.reprompt_text_answer("final_result"))

    # A schema-compatible JSON answer is accepted as text.
    output_retry_expect_call_model(run)
    outcome = run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text(%({"city":"Denver","temp":72}))),
    ))
    outcome.kind.continue?.should be_true
    output_retry_expect_done(run).output.should eq(%({"city":"Denver","temp":72}))
  end

  it "finalizes best-effort once the output retry budget is spent" do
    run = output_retry_run(retries: 0)
    output_retry_expect_call_model(run)

    outcome = run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call("call_1", "final_result", JSON.parse(%({"temp":72})))),
      executable_tool_names: ["final_result"],
      allowed_tool_names: ["final_result"],
    ))
    outcome.kind.continue?.should be_true
    output_retry_expect_done(run).output.should eq(%({"temp":72}))
  end
end
