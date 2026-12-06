require "../../spec_helper"

class ReasoningDeltaRecorder
  include Crig::AgentHook

  # {part index, delta, aggregated}
  getter observations = [] of Tuple(Int32, String, String)

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_reasoning_delta(ctx : Crig::HookContext, event : Crig::ReasoningDelta) : Crig::ObservationAction
    @observations << {event.part.index, event.delta, event.aggregated}
    Crig::ObservationAction.cont
  end
end

class StopOnReasoningDelta
  include Crig::AgentHook

  getter calls = 0

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_reasoning_delta(ctx : Crig::HookContext, event : Crig::ReasoningDelta) : Crig::ObservationAction
    @calls += 1
    Crig::ObservationAction.stop("stop before yielding reasoning")
  end
end

module Crig
  describe "streaming reasoning-delta hook conformance" do
    it "observes each fragment with its stable correlator before it is yielded" do
      recorder = ReasoningDeltaRecorder.new
      agent = AgentBuilder(FakeDeltaStreamingModel).new(
        FakeDeltaStreamingModel.new(FakeDeltaStreamingModel::Mode::ReasoningDeltaAndToolCall)
      ).tools([Completion::ToolDefinition.new("missing_tool", "test tool", JSON.parse(%({"type":"object"})))])
        .tool_server_handle(
          ToolServerHandle.with_resolver("shared-tools", ->(_name : String, _args : String) { "tool-result" })
        ).default_max_turns(2).build

      result = agent.stream_prompt("hello")
        .with_history([] of Completion::Message)
        .with_hook(recorder)
        .send_items

      recorder.observations.map(&.[1]).should eq(["step", " one"])
      recorder.observations.map(&.[2]).should eq(["step", "step one"])
      # Every fragment belongs to the same reasoning part.
      recorder.observations.map(&.[0]).uniq.size.should eq(1)
      # The reply's reasoning part leads: its start, then its fragments.
      result.items[1].assistant_item.try(&.event).try(&.event.reasoning?).should be_true
      result.items[1].assistant_item.try(&.event).try(&.text).should eq("step")
    end

    it "stops before yielding a reasoning fragment when the hook rejects it" do
      hook = StopOnReasoningDelta.new
      agent = AgentBuilder(FakeDeltaStreamingModel).new(
        FakeDeltaStreamingModel.new(FakeDeltaStreamingModel::Mode::ReasoningDeltaAndToolCall)
      ).default_max_turns(2).build

      error = expect_raises(Completion::PromptError) do
        agent.stream_prompt("hello").with_hook(hook).send_items
      end

      hook.calls.should eq(1)
      error.message.to_s.should contain("stop before yielding reasoning")
    end
  end
end
