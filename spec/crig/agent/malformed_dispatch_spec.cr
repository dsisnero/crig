require "../../spec_helper"

# The malformed-dispatch policy (upstream `run/mod.rs::malformed_tool_call_context`
# and the engine's `answer_malformed_tool_call`): a known-name call whose
# arguments are not a JSON object never runs. The invalid-call hook decides
# what the model reads instead, and a run that keeps answering malformed calls
# can be capped by consecutive-turn retries.
private def malformed_call(id : String = "call_1", name : String = "add", raw : String = "{not json") : Crig::Completion::AssistantContent
  function = Crig::Completion::ToolFunction.parse(name, raw)
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::ToolCall,
    tool_call: Crig::Completion::ToolCall.from_wire(id, function),
  )
end

private def malformed_add_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new("add", "adds", JSON.parse(%({"type":"object"})))
end

# A model that answers with the malformed call, then with text.
private class MalformedThenTextModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def initialize(@turns : Int32 = 2)
  end

  def completion(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    choice = if @requests.size <= (@turns - 1)
               Crig::OneOrMany(Crig::Completion::AssistantContent).one(
                 Crig::Completion::AssistantContent.new(
                   Crig::Completion::AssistantContent::Kind::ToolCall,
                   tool_call: Crig::Completion::ToolCall.from_wire(
                     "call_#{@requests.size}",
                     Crig::Completion::ToolFunction.parse("add", "{not json"),
                   ),
                 ),
               )
             else
               Crig::OneOrMany(Crig::Completion::AssistantContent).one(
                 Crig::Completion::AssistantContent.text("the answer"))
             end
    Crig::Completion::CompletionResponse(String).new(
      choice,
      Crig::Completion::Usage.new(total_tokens: 1),
      "raw",
      provider: "mock",
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    raise "the buffered driver must not stream"
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# Records what the invalid-call hook was asked and returns `action`.
private class MalformedPolicyHook
  include Crig::AgentHook

  getter reasons = [] of Crig::InvalidToolCallReason?
  getter args = [] of String?

  def initialize(@action : Crig::InvalidToolCallAction?)
  end

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction?
    @reasons << event.reason
    @args << event.args
    @action
  end
end

# A tool server that records every execution, so "never ran" is provable.
private def malformed_runner(model, hook : Crig::AgentHook? = nil, limit : Int32? = nil, turns : Int32 = 2)
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(turns)
    .static_tools([malformed_add_tool])
    .tool_server_handle(Crig::ToolServerHandle.with_resolver(
      "shared-tools", ->(_name : String, _args : String) { "should not run" }))
  runner.max_consecutive_malformed_tool_calls(limit) if limit
  runner.add_hook(hook) if hook
  runner
end

describe "the malformed tool-call policy" do
  it "answers with the safe feedback and never executes the call" do
    model = MalformedThenTextModel.new
    response = malformed_runner(model).run(Crig::Completion::Message.user("add 2 and 3"))

    response.output.should eq("the answer")
    # The model read the exact safe feedback, and no tool result claims a run.
    second = model.requests[1].chat_history.not_nil!.last
    feedback = second.content.first.as(Crig::Completion::UserContent).tool_result.not_nil!
    feedback.content.first.text.not_nil!.text.should eq(
      Crig::Transcript.invalid_arguments_feedback("add", "{not json"))
    feedback.error?.should be_true
  end

  it "offers the invalid-call hook the malformed reason and the raw arguments" do
    hook = MalformedPolicyHook.new(Crig::InvalidToolCallAction.retry("send the arguments as a JSON object"))
    model = MalformedThenTextModel.new
    malformed_runner(model, hook).run(Crig::Completion::Message.user("add 2 and 3"))

    hook.reasons.size.should eq(1)
    hook.reasons.first.try(&.kind.malformed_arguments?).should be_true
    hook.reasons.first.try(&.error).should eq("{not json")
    hook.args.first.should eq("{not json")

    # The hook's feedback is what the model read back.
    second = model.requests[1].chat_history.not_nil!.last
    result = second.content.first.as(Crig::Completion::UserContent).tool_result.not_nil!
    result.content.first.text.not_nil!.text.should eq("send the arguments as a JSON object")
  end

  it "reads a skipped call's result as the reason the hook gave" do
    hook = MalformedPolicyHook.new(Crig::InvalidToolCallAction.skip("not allowed here"))
    model = MalformedThenTextModel.new
    malformed_runner(model, hook).run(Crig::Completion::Message.user("add 2 and 3"))

    second = model.requests[1].chat_history.not_nil!.last
    result = second.content.first.as(Crig::Completion::UserContent).tool_result.not_nil!
    result.content.first.text.not_nil!.text.should eq("not allowed here")
    result.error?.should be_true
  end

  it "fails the run for a hook that fails or repairs the malformed call" do
    [Crig::InvalidToolCallAction.fail, Crig::InvalidToolCallAction.repair("add")].each do |action|
      hook = MalformedPolicyHook.new(action)
      model = MalformedThenTextModel.new
      error = expect_raises(Crig::Completion::PromptError) do
        malformed_runner(model, hook).run(Crig::Completion::Message.user("add 2 and 3"))
      end

      error.kind.completion_error?.should be_true
      error.message.to_s.should contain("tool `add` was called with arguments that are not a JSON object")
    end
  end

  it "caps consecutive malformed turns with the configured limit" do
    model = MalformedThenTextModel.new(turns: 5)
    runner = malformed_runner(model, nil, limit: 1, turns: 5)

    error = expect_raises(Crig::Completion::PromptError) do
      runner.run(Crig::Completion::Message.user("add 2 and 3"))
    end

    error.message.to_s.should contain("called with arguments that are not a JSON object on 2 consecutive turns")
    error.message.to_s.should contain("more than the 1 retries allowed")
  end

  it "resets the consecutive count on a clean turn" do
    # The first turn is malformed, the second answers text: the run completes
    # instead of counting a stale turn against the limit.
    model = MalformedThenTextModel.new
    response = malformed_runner(model, nil, limit: 1).run(Crig::Completion::Message.user("add 2 and 3"))
    response.output.should eq("the answer")
  end
end

# The same policy over a real provider wire: the Responses unary route answers
# the malformed call, and the hook's feedback travels back in the next request.
describe "the malformed policy over a native HTTP turn" do
  it "offers the hook the malformed call and sends its feedback back" do
    malformed_body = %({"id":"resp_1","status":"completed","model":"gpt-4o","output":[) +
                     %({"type":"function_call","id":"fc_1","call_id":"call_1","name":"add",) +
                     %("arguments":"{not json","status":"completed"}],) +
                     %("usage":{"input_tokens":2,"output_tokens":1,"total_tokens":3}})
    text_body = %({"id":"resp_2","status":"completed","model":"gpt-4o","output":[) +
                %({"type":"message","id":"msg_2","role":"assistant","status":"completed",) +
                %("content":[{"type":"output_text","text":"the answer","annotations":[]}]}],) +
                %("usage":{"input_tokens":2,"output_tokens":1,"total_tokens":3}})
    requests = 0
    server = LocalSpecServer.start do |context|
      requests += 1
      context.response.content_type = "application/json"
      context.response.print(requests == 1 ? malformed_body : text_body)
    end
    raise "localhost required" unless server
    begin
      model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(
        Crig::Providers::OpenAI::Client.new("key", server.base_url), "gpt-4o")
      hook = MalformedPolicyHook.new(Crig::InvalidToolCallAction.retry("send the arguments as a JSON object"))
      response = malformed_runner(model, hook)
        .run(Crig::Completion::Message.user("add 2 and 3"))

      response.output.should eq("the answer")
      hook.reasons.first.try(&.kind.malformed_arguments?).should be_true
      hook.args.first.should eq("{not json")
      # The second native request carries the corrective tool result.
      server.requests.size.should eq(2)
      JSON.parse(server.requests.last.body).to_s
        .should contain("send the arguments as a JSON object")
    ensure
      server.close
    end
  end
end
