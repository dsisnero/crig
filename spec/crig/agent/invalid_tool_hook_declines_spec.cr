require "../../spec_helper"

# Upstream `agent/hook.rs`'s `on_invalid_tool_call` returns
# `Option<InvalidToolCallAction>`: a hook that has no opinion declines, the
# next hook decides, and the runner's `UnhandledInvalidToolCall` policy applies
# only when every hook declines. Ported from
# `agent/runner/ignore_tests.rs` (`the_streaming_surface_applies_the_unhandled_policy`)
# plus the `RecordingHook` + repair-hook composition the engine tests rely on.
private DECLINE_UNKNOWN = "default_api"
private DECLINE_TOOL    = "add"

private def decline_unknown_call : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call(
    "tc_1", DECLINE_UNKNOWN, JSON.parse(%({"x": 2, "y": 3})))
end

private def decline_tool_definition : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    DECLINE_TOOL, "adds two numbers", JSON::Any.new({} of String => JSON::Any))
end

private def decline_text_choice(text : String) : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).message(text)
end

# The reply a model gives when it calls a tool the turn does not allow.
private def decline_unknown_reply
  Crig::StreamFinal.new(
    "mock", JSON.parse("{}"), Crig::Completion::Usage.new(total_tokens: 1), response_id: "msg_1")
end

# A unary model that calls an unknown tool, then answers.
private class DecliningBufferedModel
  include Crig::Completion::CompletionModel

  @calls = 0

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    @calls += 1
    if @calls == 1
      return Crig::Completion::CompletionResponse(String).new(
        Crig::OneOrMany(Crig::Completion::AssistantContent).one(decline_unknown_call),
        Crig::Completion::Usage.new(total_tokens: 1),
        "raw-1",
        response_id: "msg_1",
      )
    end

    Crig::Completion::CompletionResponse(String).new(
      Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("the answer is 5")),
      Crig::Completion::Usage.new(total_tokens: 2),
      "raw-2",
      response_id: "msg_2",
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    raise "the buffered driver must not stream"
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# The same two turns as a provider stream.
private class DecliningStreamedModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed driver must not call unary"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    choices = if @requests.size == 1
                [Crig::RawStreamingChoice(String).tool_call(
                  Crig::RawStreamingToolCall.new("tc_1", DECLINE_UNKNOWN, JSON.parse(%({"x": 2, "y": 3}))))]
              else
                [decline_text_choice("the answer is 5")]
              end
    Crig::StreamingCompletionResponse(String).stream_raw_choices(choices, decline_unknown_reply)
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# Observes a rejected call and declines to act on it (upstream `RecordingHook`).
private class DecliningRecorderHook
  include Crig::AgentHook

  getter rejected = [] of String

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction?
    @rejected << (event.tool_name || "")
    nil
  end
end

# Repairs the rejected call to the tool the turn does allow.
private class DecidingRepairHook
  include Crig::AgentHook

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction?
    Crig::InvalidToolCallAction.repair(DECLINE_TOOL)
  end
end

private def decline_buffered(hooks : Array(Crig::AgentHook), ignore_unhandled : Bool = false)
  model = DecliningBufferedModel.new
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(3)
    .static_tools([decline_tool_definition])
  runner.ignore_unhandled_invalid_tool_calls if ignore_unhandled
  hooks.each { |hook| runner.add_hook(hook) }
  runner.run(Crig::Completion::Message.user("go"))
end

private def decline_streamed(hooks : Array(Crig::AgentHook), ignore_unhandled : Bool = false)
  model = DecliningStreamedModel.new
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(3)
    .static_tools([decline_tool_definition])
  runner.ignore_unhandled_invalid_tool_calls if ignore_unhandled
  hooks.each { |hook| runner.add_hook(hook) }

  channel = runner.stream(Crig::Completion::Message.user("go"))
  done = nil.as(Crig::StreamDone?)
  error = nil.as(Exception?)
  committed = false
  while item = channel.receive?
    case item
    when Crig::StreamError                  then error = item.error
    when Crig::StreamDone                   then done = item
    when Crig::StreamToolExecutionCommitted then committed = true
    else
    end
  end
  raise error.as(Exception) if error
  {output: done.as(Crig::StreamDone).response.output, committed: committed}
end

# The tool calls a response's history carries, by name.
private def decline_history_calls(messages : Array(Crig::Completion::Message)?) : Array(String)
  (messages || [] of Crig::Completion::Message).flat_map(&.content).compact_map do |item|
    case item
    when Crig::Completion::AssistantContent then item.tool_call.try(&.function.name)
    else                                         nil
    end
  end
end

describe "invalid-tool hooks that decline" do
  it "lets a later hook decide on the buffered driver" do
    recorder = DecliningRecorderHook.new
    response = decline_buffered([recorder, DecidingRepairHook.new])

    response.output.should eq("the answer is 5")
    # The declining hook still observed the rejection, and the repair hook after
    # it decided the call's fate.
    recorder.rejected.should eq([DECLINE_UNKNOWN])
    decline_history_calls(response.messages).should eq([DECLINE_TOOL])
  end

  it "lets a later hook decide on the streamed driver" do
    recorder = DecliningRecorderHook.new
    result = decline_streamed([recorder, DecidingRepairHook.new])

    result[:output].should eq("the answer is 5")
    recorder.rejected.should eq([DECLINE_UNKNOWN])
    result[:committed].should be_true
  end

  it "applies the ignore policy after every hook declines" do
    # Upstream `resolve_unhandled_invalid_tool_call`: the policy answers only
    # once the hooks have declined, and the declining hooks have still seen the
    # call.
    recorder = DecliningRecorderHook.new
    response = decline_buffered([recorder], ignore_unhandled: true)

    # The rejected call was the whole turn, so the answer is empty.
    response.output.should eq("")
    recorder.rejected.should eq([DECLINE_UNKNOWN])
    decline_history_calls(response.messages).should be_empty
  end

  it "applies the ignore policy on the streamed surface" do
    recorder = DecliningRecorderHook.new
    result = decline_streamed([recorder], ignore_unhandled: true)

    result[:output].should eq("")
    recorder.rejected.should eq([DECLINE_UNKNOWN])
    result[:committed].should be_false
  end

  it "fails fast when every hook declines and the policy is the default" do
    recorder = DecliningRecorderHook.new
    error = expect_raises(Crig::Completion::PromptError) do
      decline_buffered([recorder])
    end

    error.kind.unknown_tool_call?.should be_true
    error.tool_name.should eq(DECLINE_UNKNOWN)
    recorder.rejected.should eq([DECLINE_UNKNOWN])
  end

  it "fails the streamed run when every hook declines and the policy is the default" do
    recorder = DecliningRecorderHook.new
    error = expect_raises(Crig::Completion::PromptError) do
      decline_streamed([recorder])
    end

    error.kind.unknown_tool_call?.should be_true
    recorder.rejected.should eq([DECLINE_UNKNOWN])
  end
end
