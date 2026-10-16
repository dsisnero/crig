require "../../spec_helper"

# Ported from `providers/internal/openai_chat_completions_compatible/tests.rs`
# (upstream #2613).
private def finish_reason(value : String) : Crig::Completion::FinishReason
  Crig::Completion::FinishReason.from_wire(value)
end

describe "OpenAI-compatible finish reason mapping (v0.43)" do
  it "marks only the cut-short reasons as truncated output" do
    finish_reason("length").truncated_output?.should be_true
    finish_reason("content_filter").truncated_output?.should be_true
    finish_reason("stop").truncated_output?.should be_false
    finish_reason("tool_calls").truncated_output?.should be_false
    finish_reason("whatever").truncated_output?.should be_false
  end

  it "maps model_length as truncation, not a natural stop" do
    finish_reason("model_length").kind.length?.should be_true
    finish_reason("length").kind.length?.should be_true
    finish_reason("max_tokens").kind.length?.should be_true
    finish_reason("stop").kind.stop?.should be_true
    finish_reason("some_new_reason").kind.other?.should be_true
  end
end
