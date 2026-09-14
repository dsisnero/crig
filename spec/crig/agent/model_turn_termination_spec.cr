require "../../spec_helper"

class TerminationMetadataModel
  include Crig::Completion::CompletionModel

  getter requested_caps = [] of Int64?

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    @requested_caps << request.max_tokens
    Crig::Completion::CompletionResponse(String).new(
      [Crig::Completion::AssistantContent.text("partial")],
      Crig::Completion::Usage.new(output_tokens: 16),
      "raw-attempt",
      finish_reason: Crig::Completion::FinishReason.from_wire("length"),
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    [] of String
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

class TerminationMetadataHook
  include Crig::AgentHook

  getter seen = [] of Tuple(Int32, Crig::Completion::FinishReason?, UInt64?, String)

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_completion_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::CompletionCallAction
    Crig::CompletionCallAction.patch_request(Crig::RequestPatch.new.max_tokens(32_u64))
  end

  def on_model_turn_finished(ctx : Crig::HookContext, event : Crig::ModelTurnFinished) : Crig::ModelTurnAction
    @seen << {event.turn, event.finish_reason, event.max_tokens, event.raw.as_s}
    Crig::ModelTurnAction.cont
  end
end

class RetryingTerminationModel
  include Crig::Completion::CompletionModel

  getter calls = 0

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    @calls += 1
    if @calls == 1
      Crig::Completion::CompletionResponse(String).new(
        [Crig::Completion::AssistantContent.text("partial")],
        Crig::Completion::Usage.new(output_tokens: 16),
        "first-attempt",
        finish_reason: Crig::Completion::FinishReason.from_wire("length"),
      )
    else
      Crig::Completion::CompletionResponse(String).new(
        [Crig::Completion::AssistantContent.text("complete")],
        Crig::Completion::Usage.new(output_tokens: 4),
        "second-attempt",
        finish_reason: Crig::Completion::FinishReason.from_wire("stop"),
      )
    end
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    [] of String
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

class RepeatOnLengthHook
  include Crig::AgentHook

  getter seen = [] of String

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_model_turn_finished(ctx : Crig::HookContext, event : Crig::ModelTurnFinished) : Crig::ModelTurnAction
    @seen << event.raw.as_s
    if event.finish_reason.try(&.kind.length?)
      Crig::ModelTurnAction.repeat
    else
      Crig::ModelTurnAction.cont
    end
  end
end

module Crig
  describe "model-turn termination hook conformance" do
    it "treats only cut-short finish reasons as truncation" do
      Completion::FinishReason.from_wire("length").truncated_output?.should be_true
      Completion::FinishReason.from_wire("content_filter").truncated_output?.should be_true
      Completion::FinishReason.from_wire("stop").truncated_output?.should be_false
      Completion::FinishReason.from_wire("tool_calls").truncated_output?.should be_false
      Completion::FinishReason.from_wire("gateway_reason").truncated_output?.should be_false
    end

    it "reports the normalized reason and patch-resolved cap for the exact attempt" do
      model = TerminationMetadataModel.new
      hook = TerminationMetadataHook.new

      response = AgentRunner(typeof(model)).new(model)
        .max_turns(1)
        .max_tokens(16_u64)
        .add_hook(hook)
        .run(Completion::Message.user("answer"))

      response.output.should eq("partial")
      model.requested_caps.should eq([32_i64])
      hook.seen.size.should eq(1)
      hook.seen.first[0].should eq(1)
      hook.seen.first[1].not_nil!.kind.length?.should be_true
      hook.seen.first[2].should eq(32_u64)
      hook.seen.first[3].should eq("raw-attempt")
    end

    it "retries a tool-free truncated turn with fresh request preparation" do
      model = RetryingTerminationModel.new
      hook = RepeatOnLengthHook.new

      response = AgentRunner(typeof(model)).new(model)
        .max_turns(2)
        .max_tokens(16_u64)
        .add_hook(hook)
        .run(Completion::Message.user("answer"))

      response.output.should eq("complete")
      response.completion_calls.size.should eq(2)
      model.calls.should eq(2)
      hook.seen.should eq(["first-attempt", "second-attempt"])
      response.messages.not_nil!.any? { |message| message.rag_text == "partial" }.should be_false
    end
  end
end
