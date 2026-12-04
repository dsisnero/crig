require "../../spec_helper"

# A stored text part whose citation endpoints are the top two `UInt64` values:
# an outer `JSON::Any` widens them to `Float64`, so only the parser doors keep
# them exact.
private def run_offset_text : Crig::Completion::Text
  range = Crig::Completion::DocumentRange.chars((UInt64::MAX - 1)...UInt64::MAX)
  location = Crig::Completion::SourceLocation.document(3_u32, "document", range)
  source = Crig::Completion::Source.new(location).title("Source")
  text = Crig::Completion::Text.new("answer")
  citation = Crig::Completion::Citation.new([source])
  citation.span = text.span(0...6)
  text.with_citations([citation])
end

private def run_expect_call_model(run : Crig::AgentRun)
  step = run.next_step
  raise "expected CallModel" unless step.call_model?
  step
end

private def run_expect_call_tools(run : Crig::AgentRun)
  step = run.next_step
  raise "expected CallTools" unless step.call_tools?
  step
end

private def run_tool_call_content(id : String, name : String, args : String = "{}") : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call(id, name, JSON.parse(args))
end

describe Crig::AgentRun, "serialization" do
  it "serializes and deserializes fresh run preserving max_turns and turn" do
    run = Crig::AgentRun.new(Crig::Completion::Message.user("hello"))
    restored = Crig::AgentRun.from_json(run.to_json)

    restored.max_turns.should eq(1)
    restored.turn.should eq(run.turn)
  end

  it "serializes and deserializes mid-run preserving pending tool calls" do
    run = Crig::AgentRun.new(Crig::Completion::Message.user("add 2 and 3")).max_turns(2)
    run_expect_call_model(run)

    run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        run_tool_call_content("call_1", "add"),
      ),
      allowed_tools: ["add"],
    ))
    run_expect_call_tools(run)

    restored = Crig::AgentRun.from_json(run.to_json)

    step = restored.next_step
    step.call_tools?.should be_true
    calls = step.calls.not_nil!
    calls.size.should eq(1)
    calls[0].tool_call.function.name.should eq("add")
  end

  it "resumed run completes after feeding tool results" do
    run = Crig::AgentRun.new(Crig::Completion::Message.user("add 2 and 3")).max_turns(2)
    run_expect_call_model(run)

    run.model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        run_tool_call_content("call_1", "add")),
      allowed_tools: ["add"],
    ))
    run_expect_call_tools(run)

    restored = Crig::AgentRun.from_json(run.to_json)
    tc = run_expect_call_tools(restored).calls.not_nil![0].tool_call

    result = Crig.spec_tool_result(tc.id, "7")
    restored.tool_results([result])

    restored.next_step.call_model?.should be_true
  end

  it "round-trips the step machine's full state, including a full-width offset" do
    # The prompt carries a full-width stored offset: only the parser doors keep
    # both `UInt64` endpoints exact.
    prompt = Crig::Completion::Message.user(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Text, text: run_offset_text))
    run = Crig::AgentRun.new(prompt)
      .max_turns(3)
      .max_invalid_tool_call_retries(2)
      .with_tool_choice(Crig::Completion::ToolChoice.auto)
      .with_output_validation(JSON.parse(%({"type":"object"})), 2)
    run_expect_call_model(run)

    run.record_model_response(Crig::ModelTurn.new(
      response_id: "resp_1",
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("the answer"),
      ),
      usage: Crig::Completion::Usage.new(input_tokens: 4, output_tokens: 2, total_tokens: 6),
      executable_tool_names: ["add"],
      allowed_tool_names: ["add"],
    ))

    restored = Crig::AgentRun.from_json(run.to_json)

    restored.max_turns.should eq(3)
    restored.max_invalid_tool_call_retries.should eq(2)
    restored.max_output_retries.should eq(2)
    restored.tool_choice.try(&.auto?).should be_true
    restored.output_schema.should_not be_nil
    restored.usage.total_tokens.should eq(6)
    restored.completion_calls.size.should eq(1)
    # The completion call survives exactly as the live run holds it.
    restored.completion_calls.first.to_json.should eq(run.completion_calls.first.to_json)
    restored.turn.should eq(run.turn)

    # A full-width stored offset survives the envelope exactly.
    text = restored.messages.first.content.first
      .as(Crig::Completion::UserContent).text.not_nil!
    within = text.citations.first.sources[0].location.within.not_nil!
    within.start.should eq(UInt64::MAX - 1)
    within.end.should eq(UInt64::MAX)
    restored.messages.first.content.first.to_json.should eq(prompt.content.first.to_json)

    # The parked turn still resolves the way the live one would.
    step = restored.next_step
    step.done?.should be_true
    step.response.try(&.output).should eq("the answer")
  end

  it "round-trips the skipped result a resolved call carries" do
    run = Crig::AgentRun.new(Crig::Completion::Message.user("add 2 and 3")).max_turns(3)
    run_expect_call_model(run)
    run.record_model_response(Crig::ModelTurn.new(
      choice: Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.tool_call(
          "call_1", "unknown", JSON.parse(%({"x": 1}))),
      ),
      executable_tool_names: ["add"],
      allowed_tool_names: ["add"],
    ))
    run.advance_model_turn
    run.resolve_invalid_tool_call(Crig::InvalidToolCallHookAction.skip("not allowed here"))

    restored = Crig::AgentRun.from_json(run.to_json)
    pending = run_expect_call_tools(restored).calls.not_nil!.first
    pending.preresolved_result.should_not be_nil
    pending.preresolved_result.not_nil!.tool_result.try(&.content.first.text.try(&.text))
      .should eq("not allowed here")
  end

  it "refuses an envelope written by another format" do
    expect_raises(Exception, "resume refused") do
      Crig::AgentRun.from_json(%({"format":1,"max_turns":1}))
    end
  end
end
