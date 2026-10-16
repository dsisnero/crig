require "../../../spec_helper"

# Ported from
# `providers/internal/openai_chat_completions_compatible/tests.rs`
# (upstream #2258-B6).
private def compatible_sse_error(data : String)
  Crig::Providers::Internal::OpenAICompatible.provider_response_from_compatible_sse_data(data)
end

describe "OpenAI-compatible SSE error detection (v0.43)" do
  it "covers only the cut-short finish reasons as truncation" do
    Crig::Completion::FinishReason.from_wire("length").truncated_output?.should be_true
    Crig::Completion::FinishReason.from_wire("content_filter").truncated_output?.should be_true
    Crig::Completion::FinishReason.from_wire("stop").truncated_output?.should be_false
    Crig::Completion::FinishReason.from_wire("tool_calls").truncated_output?.should be_false
    Crig::Completion::FinishReason.from_wire("whatever").truncated_output?.should be_false
  end

  describe ".provider_response_from_compatible_sse_data" do
    it "treats a null, empty, or absent error as no error" do
      compatible_sse_error(%({"error":null})).should be_nil
      compatible_sse_error(%({"error":null,"usage":{"total_tokens":3}})).should be_nil
      compatible_sse_error(%({"error":""})).should be_nil
      compatible_sse_error(%({"choices":[{"delta":{"content":"hi"}}]})).should be_nil
    end

    it "lets a non-empty choices array win over an error field" do
      compatible_sse_error(%({"error":"metadata","choices":[{"delta":{"content":"hi"}}]})).should be_nil
      compatible_sse_error(%({"error":{"message":"x"},"choices":[{"delta":{"content":"hi"}}]})).should be_nil
    end

    it "detects a non-empty string error and preserves the raw body" do
      body = %({"error":"oops"})
      error = compatible_sse_error(body)
      error.should_not be_nil
      error.not_nil!.provider_response_body.should eq(body)
      error.not_nil!.provider_response_status.should be_nil
    end

    it "detects an object error envelope and preserves the raw body" do
      body = %({"error":{"message":"rate limited","type":"rate_limit_error"}})
      error = compatible_sse_error(body)
      error.should_not be_nil
      error.not_nil!.provider_response_body.should eq(body)
      error.not_nil!.provider_response_status.should be_nil
    end

    it "is not masked by an empty or null choices value" do
      masked = %({"error":{"message":"rate limited"},"choices":[]})
      error = compatible_sse_error(masked)
      error.should_not be_nil
      error.not_nil!.provider_response_body.should eq(masked)
      compatible_sse_error(%({"error":{"message":"rate limited"},"choices":null})).should_not be_nil
    end
  end
end
