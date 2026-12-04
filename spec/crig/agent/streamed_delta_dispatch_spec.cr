require "../../spec_helper"

# Upstream `agent/streaming/tests.rs`: a streamed turn forwards the model's
# reasoning fragments and each validated call's whole arguments to the
# consumer, and observes both as hook events before it does. A stop from either
# observation cancels the run before anything reaches the consumer, and a call
# the turn rejects never streams its arguments at all.
private DELTA_TOOL = "add"

# One scripted reply: its choices, then the terminal record the fold carries.
private def delta_reply(choices : Array(Crig::RawStreamingChoice(String)), total : Int64 = 3)
  final = Crig::StreamFinal.new(
    "mock",
    JSON.parse("{}"),
    Crig::Completion::Usage.new(total_tokens: total),
    response_id: "msg_1",
  )
  Crig::StreamingCompletionResponse(String).stream_raw_choices(choices, final)
end

private def delta_text(text : String) : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).message(text)
end

private def delta_reasoning(text : String, id : String? = nil) : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).reasoning_delta(id, text)
end

private def delta_call(
  name : String,
  args : JSON::Any,
  id : String = "tool_1",
  call_id : String? = "call_0",
) : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).tool_call(
    Crig::RawStreamingToolCall.new(id, name, args, "internal_#{id}", call_id))
end

private def delta_name_fragment(name : String, id : String = "tool_1") : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).tool_call_delta(
    id, "internal_#{id}", Crig::ToolCallDeltaContent.name(name))
end

private def delta_args_fragment(args : String, id : String = "tool_1") : Crig::RawStreamingChoice(String)
  Crig::RawStreamingChoice(String).tool_call_delta(
    id, "internal_#{id}", Crig::ToolCallDeltaContent.delta(args))
end

# A model that plays one scripted reply per attempt.
private class ScriptedDeltaModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def initialize(@replies : Array(Array(Crig::RawStreamingChoice(String))))
    @attempt = 0
  end

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed runner must not fall back to a unary completion"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    choices = @replies[@attempt]? || [delta_text("done")]
    @attempt += 1
    delta_reply(choices, 3_i64)
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# Records the streaming observations a run dispatches.
private class DeltaObserveHook
  include Crig::AgentHook

  # {reasoning id, delta, aggregated}
  getter reasoning = [] of Tuple(String, String, String)
  # {provider call id, tool name, whole arguments}
  getter tool_calls = [] of Tuple(String?, String, String)
  getter model_turns = 0

  def initialize(@stop_on_reasoning : String? = nil, @stop_on_tool_call : String? = nil, @retry_turns : Int32 = 0)
  end

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_reasoning_delta(ctx : Crig::HookContext, event : Crig::ReasoningDelta) : Crig::ObservationAction
    @reasoning << {event.id, event.delta, event.aggregated}
    if reason = @stop_on_reasoning
      Crig::ObservationAction.stop(reason)
    else
      Crig::ObservationAction.cont
    end
  end

  def on_tool_call_delta(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ObservationAction
    @tool_calls << {event.tool_call_id, event.tool_name || "", event.delta || ""}
    if reason = @stop_on_tool_call
      Crig::ObservationAction.stop(reason)
    else
      Crig::ObservationAction.cont
    end
  end

  def on_model_turn_finished(ctx : Crig::HookContext, event : Crig::ModelTurnFinished) : Crig::ModelTurnAction
    @model_turns += 1
    return Crig::ModelTurnAction.cont if @model_turns > @retry_turns

    Crig::ModelTurnAction.retry("try again")
  end
end

# Retries a streamed call the turn does not allow, with corrective feedback.
private class RetryInvalidToAddHook
  include Crig::AgentHook

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction
    Crig::InvalidToolCallAction.retry("use the add tool instead")
  end
end

# One streamed run's observable outcome.
private def delta_observe(
  replies : Array(Array(Crig::RawStreamingChoice(String))),
  hooks : Array(Crig::AgentHook),
  max_turns : Int32 = 2,
  retries : Int32 = 1,
)
  model = ScriptedDeltaModel.new(replies)
  runner = Crig::AgentRunner(typeof(model)).new(model)
    .max_turns(max_turns)
    .max_invalid_tool_call_retries(retries)
    .static_tools([delta_tool_definition])
  hooks.each { |hook| runner.add_hook(hook) }

  channel = runner.stream(Crig::Completion::Message.user("stream a tool call"))
  items = [] of Crig::DriveItem
  error = nil.as(Exception?)
  while item = channel.receive?
    case item
    when Crig::StreamError then error = item.error
    else                        items << item.as(Crig::DriveItem)
    end
  end
  {items: items, error: error, requests: model.requests}
end

private def delta_tool_definition : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    DELTA_TOOL, "adds two numbers", JSON::Any.new({} of String => JSON::Any))
end

private def delta_calls(items : Array(Crig::DriveItem)) : Array(Crig::Completion::ToolCall)
  items.compact_map { |item| item.as?(Crig::StreamToolCall).try(&.call) }
end

private def delta_argument_items(items : Array(Crig::DriveItem)) : Array(Crig::StreamToolCallDelta)
  items.compact_map { |item| item.as?(Crig::StreamToolCallDelta) }
end

private def delta_reasoning_items(items : Array(Crig::DriveItem)) : Array(Crig::StreamReasoningDelta)
  items.compact_map { |item| item.as?(Crig::StreamReasoningDelta) }
end

private def delta_final_output(items : Array(Crig::DriveItem)) : String?
  items.find { |item| item.is_a?(Crig::StreamDone) }.as?(Crig::StreamDone).try(&.response.output)
end

describe "streamed reasoning and tool-call delta dispatch" do
  it "buffers a call's fragments until it closes, then streams them once" do
    hook = DeltaObserveHook.new
    observed = delta_observe(
      [
        [
          delta_args_fragment(%({"x":1,)),
          delta_name_fragment(DELTA_TOOL),
          delta_args_fragment(%("y":2})),
          delta_call(DELTA_TOOL, JSON.parse(%({"x": 1, "y": 2}))),
        ],
        [delta_text("3")],
      ],
      [hook])

    observed[:error].should be_nil
    items = observed[:items]
    delta_final_output(items).should eq("3")

    # The buffered fragments close as one call: its whole arguments, then the
    # call itself.
    arguments = delta_argument_items(items)
    arguments.size.should eq(1)
    arguments.first.tool_name.should eq(DELTA_TOOL)
    arguments.first.arguments.should eq(%({"x":1,"y":2}))

    calls = delta_calls(items)
    calls.size.should eq(1)
    calls.first.function.name.should eq(DELTA_TOOL)
    calls.first.function.arguments.should eq(JSON.parse(%({"x": 1, "y": 2})))

    # The hook observes the call once, whole, under the provider's call id.
    hook.tool_calls.should eq([{"call_0", DELTA_TOOL, %({"x":1,"y":2})}])
  end

  it "streams a named call's arguments once, after the hook continues" do
    hook = DeltaObserveHook.new
    observed = delta_observe(
      [
        [
          delta_name_fragment(DELTA_TOOL),
          delta_args_fragment(%({"x":1,)),
          delta_args_fragment(%("y":2})),
          delta_call(DELTA_TOOL, JSON.parse(%({"x": 1, "y": 2}))),
        ],
        [delta_text("3")],
      ],
      [hook])

    observed[:error].should be_nil
    delta_argument_items(observed[:items]).map(&.arguments).should eq([%({"x":1,"y":2})])
    hook.tool_calls.map(&.[2]).should eq([%({"x":1,"y":2})])
  end

  it "ends the run when the tool-call-delta hook stops, before the emit" do
    hook = DeltaObserveHook.new(stop_on_tool_call: "stop on tool call delta")
    later = DeltaObserveHook.new
    observed = delta_observe(
      [
        [
          delta_name_fragment(DELTA_TOOL),
          delta_args_fragment(%({"x":1})),
          delta_call(DELTA_TOOL, JSON.parse(%({"x": 1}))),
        ],
      ],
      [hook, later])

    error = observed[:error].as(Crig::Completion::PromptError)
    error.kind.prompt_cancelled?.should be_true
    error.reason.should eq("stop on tool call delta")

    # The hook observed the delta; nothing of the call reached the consumer and
    # the later hook was never dispatched.
    hook.tool_calls.size.should eq(1)
    hook.tool_calls.first[2].should eq(%({"x":1}))
    later.tool_calls.should be_empty
    delta_argument_items(observed[:items]).should be_empty
    delta_calls(observed[:items]).should be_empty
    delta_final_output(observed[:items]).should be_nil
  end

  it "observes interleaved reasoning deltas per part before forwarding them" do
    hook = DeltaObserveHook.new
    observed = delta_observe(
      [[delta_reasoning("first "), delta_reasoning("beta", "rs_b"), delta_reasoning("second")]],
      [hook])

    observed[:error].should be_nil

    # Interleaved parts stay apart, and each delta reports its own part's
    # aggregation.
    hook.reasoning.map { |event| {event[1], event[2]} }.should eq([
      {"first ", "first "},
      {"beta", "beta"},
      {"second", "first second"},
    ])
    # A fragment correlates with its part: the named part keeps the provider's
    # id, and the parts the reply never named share one minted correlator.
    named = hook.reasoning[1][0]
    unnamed = [hook.reasoning[0][0], hook.reasoning[2][0]]
    named.should eq("rs_b")
    unnamed.uniq.size.should eq(1)
    unnamed.first.should_not eq(named)

    # The consumer sees the same fragments, named by the same parts.
    items = delta_reasoning_items(observed[:items])
    items.map { |item| {item.delta, item.aggregated} }.should eq([
      {"first ", "first "},
      {"beta", "beta"},
      {"second", "first second"},
    ])
    items.map(&.reasoning_id).should eq(hook.reasoning.map(&.[0]))
  end

  it "ends the run when the reasoning-delta hook stops, before the emit" do
    hook = DeltaObserveHook.new(stop_on_reasoning: "stop on reasoning delta")
    later = DeltaObserveHook.new
    observed = delta_observe(
      [[delta_reasoning("blocked", "rs_1"), delta_reasoning("later", "rs_1")]],
      [hook, later])

    error = observed[:error].as(Crig::Completion::PromptError)
    error.kind.prompt_cancelled?.should be_true
    error.reason.should eq("stop on reasoning delta")

    hook.reasoning.should eq([{"rs_1", "blocked", "blocked"}])
    later.reasoning.should be_empty
    delta_reasoning_items(observed[:items]).should be_empty
    delta_final_output(observed[:items]).should be_nil
  end

  it "observes a retried turn's reasoning deltas before the retry" do
    hook = DeltaObserveHook.new(retry_turns: 1)
    observed = delta_observe(
      [
        [delta_reasoning("rejected")],
        [delta_reasoning("accepted")],
      ],
      [hook],
      max_turns: 2)

    observed[:error].should be_nil
    hook.model_turns.should eq(2)
    hook.reasoning.map(&.[1]).should eq(["rejected", "accepted"])
  end

  it "never streams a rejected call's arguments" do
    hook = DeltaObserveHook.new
    retry_hook = RetryInvalidToAddHook.new
    observed = delta_observe(
      [
        [
          delta_call(DELTA_TOOL, JSON.parse(%({"x": 1, "y": 2})), id: "tool_0", call_id: "call_0"),
          delta_call("default_api", JSON.parse(%({"x": 2})), id: "tool_1", call_id: "call_1"),
        ],
        [delta_text("retried")],
      ],
      [retry_hook, hook])

    observed[:error].should be_nil
    delta_final_output(observed[:items]).should eq("retried")

    # Only the validated call streams its arguments and its end.
    hook.tool_calls.map(&.[1]).should eq([DELTA_TOOL])
    delta_argument_items(observed[:items]).map(&.tool_name).should eq([DELTA_TOOL])
    delta_calls(observed[:items]).map(&.function.name).should eq([DELTA_TOOL])
    # The rejected call's turn was rolled back, so no tool ever ran.
    observed[:items].any? { |item| item.is_a?(Crig::StreamToolExecutionCommitted) }.should be_false
  end
end
