require "../../spec_helper"

# Upstream `agent/streaming/tests.rs`: a streamed turn forwards the model's
# items as they arrive, and observes text, reasoning fragments and each
# argument fragment of an allowed call as hook events before it does. A call
# naming a tool the turn does not allow is held until its end resolves it; a
# repair replays the held items under the replacement name, and a retry or skip
# never surfaces them at all. A stop from any observation cancels the run
# before the item reaches the consumer.
private DELTA_TOOL = "add"

# One call's part: its start, its argument fragments, and its validated end.
private def delta_call_items(
  name : String,
  fragments : Array(String),
  call_id : String = "call_0",
  part : Int32 = 0,
  arguments : JSON::Any? = nil,
) : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
  tool_call = Crig::Completion::ToolCall.from_wire(
    call_id,
    Crig::Completion::ToolFunction.new(name, arguments || JSON.parse(fragments.join)),
  )
  [
    SpecNative.item(SpecNative::Event.start(SpecNative.part(part), SpecNative::PartKind::ToolCall, name)),
    *fragments.map { |fragment| SpecNative.item(SpecNative::Event.arguments(SpecNative.part(part), fragment)) },
    SpecNative.item(SpecNative::Event.ended(
      SpecNative.part(part),
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: tool_call))),
  ]
end

private def delta_text_items(text : String, part : Int32 = 0) : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
  SpecNative.items([Crig::Completion::AssistantContent.text(text)])
end

# A model that plays one scripted item sequence per attempt.
private class ScriptedDeltaModel
  include Crig::Completion::CompletionModel

  getter requests = [] of Crig::Completion::Request::CompletionRequest

  def initialize(@replies : Array(Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))))
    @attempt = 0
  end

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    raise "the streamed runner must not fall back to a unary completion"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @requests << request
    items = @replies[@attempt]? || delta_text_items("done")
    @attempt += 1
    SpecNative.event_reply(items, usage: Crig::Completion::Usage.new(total_tokens: 3), response_id: "msg_1")
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

# Records the streaming observations a run dispatches.
private class DeltaObserveHook
  include Crig::AgentHook

  # {part, delta, aggregated}
  getter reasoning = [] of Tuple(Int32, String, String)
  # {part, tool name, fragment, aggregated}
  getter tool_calls = [] of Tuple(Int32, String, String, String)
  getter model_turns = 0

  def initialize(@stop_on_reasoning : String? = nil, @stop_on_tool_call : String? = nil, @retry_turns : Int32 = 0)
  end

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_reasoning_delta(ctx : Crig::HookContext, event : Crig::ReasoningDelta) : Crig::ObservationAction
    @reasoning << {event.part.index, event.delta, event.aggregated}
    if reason = @stop_on_reasoning
      Crig::ObservationAction.stop(reason)
    else
      Crig::ObservationAction.cont
    end
  end

  def on_tool_call_delta(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ObservationAction
    @tool_calls << {event.part.not_nil!.index, event.tool_name || "", event.delta || "", event.aggregated || ""}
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

# Repairs a streamed call the turn does not allow to the tool it does.
private class RepairInvalidToAddHook
  include Crig::AgentHook

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction
    Crig::InvalidToolCallAction.repair(DELTA_TOOL)
  end
end

# One streamed run's observable outcome.
private def delta_observe(
  replies : Array(Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))),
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

private def delta_final_output(items : Array(Crig::DriveItem)) : String?
  items.find { |item| item.is_a?(Crig::StreamDone) }.as?(Crig::StreamDone).try(&.response.output)
end

describe "streamed reasoning and tool-call delta dispatch" do
  it "streams an allowed call's argument fragments as they arrive, then its validated end" do
    hook = DeltaObserveHook.new
    observed = delta_observe(
      [
        delta_call_items(DELTA_TOOL, [%({"x":1,), %("y":2})]),
        delta_text_items("3"),
      ],
      [hook])

    observed[:error].should be_nil
    items = observed[:items]
    delta_final_output(items).should eq("3")

    # Every fragment reaches the consumer as it arrives, and the part ends
    # with the validated call.
    SpecNative.arguments(items).should eq([%({"x":1,), %("y":2})])
    calls = SpecNative.calls(items)
    calls.size.should eq(1)
    calls.first.function.name.should eq(DELTA_TOOL)
    calls.first.function.arguments.should eq(JSON.parse(%({"x": 1, "y": 2})))
    SpecNative.start_names(items).should eq([DELTA_TOOL])

    # The hook observes each fragment with the part it belongs to.
    hook.tool_calls.should eq([
      {0, DELTA_TOOL, %({"x":1,), %({"x":1,)},
      {0, DELTA_TOOL, %("y":2}), %({"x":1,"y":2})},
    ])
  end

  it "holds a rejected call's items and never streams them when the turn is retried" do
    hook = DeltaObserveHook.new
    observed = delta_observe(
      [
        delta_call_items("default_api", [%({"x":1})], call_id: "call_1"),
        delta_text_items("retried"),
      ],
      [RetryInvalidToAddHook.new, hook])

    observed[:error].should be_nil
    delta_final_output(observed[:items]).should eq("retried")

    # The rejected call's start and arguments stayed held: nothing of it
    # reached the consumer, and the hook never observed its fragments.
    SpecNative.arguments(observed[:items]).should be_empty
    SpecNative.calls(observed[:items]).should be_empty
    hook.tool_calls.should be_empty
    observed[:items].any? { |item| item.is_a?(Crig::StreamToolExecutionCommitted) }.should be_false
  end

  it "replays a repaired call's held items under the replacement name" do
    observed = delta_observe(
      [
        delta_call_items("default_api", [%({"x":1})], call_id: "call_1"),
        delta_text_items("answer"),
      ],
      [RepairInvalidToAddHook.new])

    observed[:error].should be_nil

    # The held start streams under the repaired name, its arguments follow, and
    # the part ends with the call the turn accepted.
    SpecNative.start_names(observed[:items]).should eq([DELTA_TOOL])
    SpecNative.arguments(observed[:items]).should eq([%({"x":1})])
    calls = SpecNative.calls(observed[:items])
    calls.map(&.function.name).should eq([DELTA_TOOL])
    calls.first.id.wire.should eq("call_1")
  end

  it "ends the run when the tool-call-delta hook stops, before the emit" do
    hook = DeltaObserveHook.new(stop_on_tool_call: "stop on tool call delta")
    later = DeltaObserveHook.new
    observed = delta_observe(
      [
        delta_call_items(DELTA_TOOL, [%({"x":1})]),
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
    SpecNative.arguments(observed[:items]).should be_empty
    SpecNative.calls(observed[:items]).should be_empty
    delta_final_output(observed[:items]).should be_nil
  end

  it "observes interleaved reasoning deltas per part before forwarding them" do
    hook = DeltaObserveHook.new
    first = SpecNative.part(0)
    second = SpecNative.part(1)
    third = SpecNative.part(2)
    events = [
      SpecNative.item(SpecNative::Event.start(first, SpecNative::PartKind::Reasoning)),
      SpecNative.item(SpecNative::Event.reasoning(first, "first ")),
      SpecNative.item(SpecNative::Event.start(second, SpecNative::PartKind::Reasoning)),
      SpecNative.item(SpecNative::Event.reasoning(second, "beta")),
      SpecNative.item(SpecNative::Event.start(third, SpecNative::PartKind::Reasoning)),
      SpecNative.item(SpecNative::Event.reasoning(third, "second")),
    ]
    observed = delta_observe([events], [hook])

    observed[:error].should be_nil

    # Interleaved parts stay apart, and each delta reports its own part's
    # aggregation.
    hook.reasoning.map { |event| {event[1], event[2]} }.should eq([
      {"first ", "first "},
      {"beta", "beta"},
      {"second", "second"},
    ])
    hook.reasoning.map(&.[0]).should eq([0, 1, 2])

    # The consumer sees the same fragments, under the same parts.
    SpecNative.reasoning(observed[:items]).should eq(["first ", "beta", "second"])
  end

  it "ends the run when the reasoning-delta hook stops, before the emit" do
    hook = DeltaObserveHook.new(stop_on_reasoning: "stop on reasoning delta")
    later = DeltaObserveHook.new
    part = SpecNative.part(0)
    observed = delta_observe(
      [[
        SpecNative.item(SpecNative::Event.start(part, SpecNative::PartKind::Reasoning)),
        SpecNative.item(SpecNative::Event.reasoning(part, "blocked")),
        SpecNative.item(SpecNative::Event.reasoning(part, "later")),
      ]],
      [hook, later])

    error = observed[:error].as(Crig::Completion::PromptError)
    error.kind.prompt_cancelled?.should be_true
    error.reason.should eq("stop on reasoning delta")

    hook.reasoning.should eq([{0, "blocked", "blocked"}])
    later.reasoning.should be_empty
    SpecNative.reasoning(observed[:items]).should be_empty
    delta_final_output(observed[:items]).should be_nil
  end

  it "observes a retried turn's reasoning deltas before the retry" do
    hook = DeltaObserveHook.new(retry_turns: 1)
    part = SpecNative.part(0)
    reasoning = ->(text : String) do
      [
        SpecNative.item(SpecNative::Event.start(part, SpecNative::PartKind::Reasoning)),
        SpecNative.item(SpecNative::Event.reasoning(part, text)),
      ]
    end
    observed = delta_observe(
      [
        reasoning.call("rejected"),
        reasoning.call("accepted"),
      ],
      [hook],
      max_turns: 2)

    observed[:error].should be_nil
    hook.model_turns.should eq(2)
    hook.reasoning.map(&.[1]).should eq(["rejected", "accepted"])
  end
end
