require "../../spec_helper"

# Upstream `agent/engine/tests.rs`:
# `recovered_turn_suppresses_completion_response_on_both_drivers` and
# `invalid_tool_call_repair_parity_across_run_and_stream`. A turn whose
# invalid call a hook repaired is a *recovered* turn: neither the response
# observer nor `ModelTurnFinished` fires for it, and the buffered and streamed
# drivers reach the same answer, hook sequence, tool results and history.
private PARITY_TOOL    = "add"
private PARITY_UNKNOWN = "default_api"

private def parity_invalid_call : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call(
    "tc_1", PARITY_UNKNOWN, JSON.parse(%({"x": 2, "y": 3})))
end

# A unary model that answers with the invalid call, then with the answer.
private class BufferedRecoveredModel
  include Crig::Completion::CompletionModel

  @calls = 0

  def initialize(@valid_sibling : Bool = false)
  end

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    @calls += 1
    if @calls == 1
      contents = [Crig::Completion::AssistantContent.text("let me compute that")]
      if @valid_sibling
        contents << Crig::Completion::AssistantContent.tool_call(
          "tc_2", PARITY_TOOL, JSON.parse(%({"x": 2, "y": 3})))
      end
      contents << parity_invalid_call
      return Crig::Completion::CompletionResponse(String).new(
        Crig::OneOrMany(Crig::Completion::AssistantContent).many(contents),
        Crig::Completion::Usage.new(total_tokens: 1),
        "raw-1",
        response_id: "msg_1",
        provider: "mock",
      )
    end

    Crig::Completion::CompletionResponse(String).new(
      Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("the answer is 5")),
      Crig::Completion::Usage.new(total_tokens: 2),
      "raw-2",
      response_id: "msg_2",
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

# The same two turns as a provider stream.
private class StreamedRecoveredModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed driver must not call unary"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    return parity_reply([
      parity_text_choice("let me compute that"),
      Crig::RawStreamingChoice(String).tool_call(
        Crig::RawStreamingToolCall.new("tc_1", PARITY_UNKNOWN, JSON.parse(%({"x": 2, "y": 3})))),
    ], "msg_1") if @requests.size == 1

    parity_reply([parity_text_choice("the answer is 5")], "msg_2")
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

private def parity_text_choice(text : String) : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).message(text)
end

private def parity_reply(choices : Array(Crig::RawStreamingChoice(String)), message_id : String)
  final = Crig::StreamFinal.new(
    "mock", JSON.parse("{}"), Crig::Completion::Usage.new(total_tokens: 1), response_id: message_id)
  Crig::StreamingCompletionResponse(String).stream_raw_choices(choices, final)
end

# Records one run's hook sequence, repairing the invalid call it is given.
private class ParityRecorderHook
  include Crig::AgentHook

  getter events = [] of String
  # {provider call id, tool name, result text}
  getter tool_results = [] of Tuple(String?, String, String)

  def initialize(@repair_to : String? = nil)
  end

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_completion_response(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ObservationAction
    @events << "completion_response"
    Crig::ObservationAction.cont
  end

  def on_model_turn_finished(ctx : Crig::HookContext, event : Crig::ModelTurnFinished) : Crig::ModelTurnAction
    @events << "model_turn_finished"
    Crig::ModelTurnAction.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction?
    @events << "invalid_tool_call:#{event.tool_name}"
    if name = @repair_to
      Crig::InvalidToolCallAction.repair(name)
    end
  end

  def on_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ToolCallAction
    @events << "tool_call:#{event.tool_name}"
    Crig::ToolCallAction.cont
  end

  def on_tool_result(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ToolResultAction
    @events << "tool_result:#{event.tool_name}"
    @tool_results << {event.tool_call_id, event.tool_name || "", event.result || ""}
    Crig::ToolResultAction.cont
  end
end

private def parity_tool_definition : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    PARITY_TOOL, "adds two numbers", JSON::Any.new({} of String => JSON::Any))
end

# One buffered run's observable outcome.
private def parity_buffered(
  hook : ParityRecorderHook,
  ignore_unhandled : Bool = false,
  valid_sibling : Bool = false,
)
  model = BufferedRecoveredModel.new(valid_sibling)
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(3)
    .static_tools([parity_tool_definition])
    .add_hook(hook)
  runner.ignore_unhandled_invalid_tool_calls if ignore_unhandled
  response = runner.run(Crig::Completion::Message.user("add 2 and 3"))
  {output: response.output, messages: response.messages}
end

# One streamed run's observable outcome.
private def parity_streamed(hook : ParityRecorderHook)
  model = StreamedRecoveredModel.new
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(3)
    .static_tools([parity_tool_definition])
    .add_hook(hook)
  channel = runner.stream(Crig::Completion::Message.user("add 2 and 3"))
  done = nil.as(Crig::StreamDone?)
  while item = channel.receive?
    case item
    when Crig::StreamError then raise item.error
    when Crig::StreamDone  then done = item
    else
    end
  end
  response = done.as(Crig::StreamDone).response
  {output: response.output, messages: response.messages}
end

describe "recovered model turns" do
  it "suppresses the response and turn hooks for a recovered buffered turn" do
    hook = ParityRecorderHook.new(PARITY_TOOL)
    result = parity_buffered(hook)

    result[:output].should eq("the answer is 5")
    # Only the accepted turn fires the two per-turn hooks: the recovered turn
    # the repaired call came from must not be counted or reported.
    hook.events.count("completion_response").should eq(1)
    hook.events.count("model_turn_finished").should eq(1)
    hook.events.should contain("invalid_tool_call:#{PARITY_UNKNOWN}")
  end

  it "suppresses the same hooks on the streamed driver" do
    hook = ParityRecorderHook.new(PARITY_TOOL)
    result = parity_streamed(hook)

    result[:output].should eq("the answer is 5")
    hook.events.count("completion_response").should eq(1)
    hook.events.count("model_turn_finished").should eq(1)
    hook.events.should contain("invalid_tool_call:#{PARITY_UNKNOWN}")
  end

  it "keeps the per-turn hooks for a turn the ignore policy recovered" do
    # Upstream `resolve_unhandled_invalid_tool_call`: `Ignore` removes the call
    # without suppressing the response hooks or the turn's siblings.
    hook = ParityRecorderHook.new
    result = parity_buffered(hook, ignore_unhandled: true, valid_sibling: true)

    result[:output].should eq("the answer is 5")
    # The ignored turn is not a recovered one: its two hooks still fire, and the
    # valid sibling call still runs.
    hook.events.count("completion_response").should eq(2)
    hook.events.count("model_turn_finished").should eq(2)
    hook.events.count("tool_call:#{PARITY_TOOL}").should eq(1)
    hook.events.count("tool_result:#{PARITY_TOOL}").should eq(1)
    # The hook was asked first and declined; the policy then dropped the call.
    hook.events.should contain("invalid_tool_call:#{PARITY_UNKNOWN}")

    # Nothing of the ignored call entered history, and no result answers it.
    messages = result[:messages].as(Array(Crig::Completion::Message))
    calls = messages.flat_map(&.content).compact_map do |item|
      case item
      when Crig::Completion::AssistantContent then item.tool_call
      else                                         nil
      end
    end
    calls.map(&.function.name).should eq([PARITY_TOOL])
  end

  it "reaches the same answer through both drivers" do
    buffered_hook = ParityRecorderHook.new(PARITY_TOOL)
    buffered = parity_buffered(buffered_hook)
    streamed_hook = ParityRecorderHook.new(PARITY_TOOL)
    streamed = parity_streamed(streamed_hook)

    buffered[:output].should eq("the answer is 5")
    streamed[:output].should eq(buffered[:output])

    # Both drivers observed the same sequence: the invalid call, the repaired
    # tool, its result, and only then the accepted turn's two hooks.
    streamed_hook.events.should eq(buffered_hook.events)
    buffered_hook.events.first.should eq("invalid_tool_call:#{PARITY_UNKNOWN}")
    buffered_hook.events.count("completion_response").should eq(1)
    buffered_hook.events.count("model_turn_finished").should eq(1)
    buffered_hook.events.count("tool_call:#{PARITY_TOOL}").should eq(1)
    buffered_hook.events.count("tool_result:#{PARITY_TOOL}").should eq(1)
    # The rejection is resolved before the repaired call can run.
    buffered_hook.events.index("invalid_tool_call:#{PARITY_UNKNOWN}")
      .as(Int32).should be < buffered_hook.events.index("tool_call:#{PARITY_TOOL}").as(Int32)

    # The repaired tool ran once, under its replacement name.
    buffered_hook.tool_results.size.should eq(1)
    streamed_hook.tool_results.should eq(buffered_hook.tool_results)
    buffered_hook.tool_results.first[1].should eq(PARITY_TOOL)

    # Same final history, message for message.
    buffered[:messages].should_not be_nil
    streamed[:messages].should eq(buffered[:messages])
  end
end
