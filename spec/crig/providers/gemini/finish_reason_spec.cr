require "../../../spec_helper"

private def gemini_response_with_finish_reason(reason : String) : Crig::Providers::Gemini::GenerateContentResponse
  Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
    "responseId":"resp_finish","candidates":[{
      "content":{"role":"model","parts":[{"text":"hi"}]},"finishReason":#{reason.to_json}
    }]
  }))
end

describe "Gemini unary finish reasons" do
  it "normalizes documented stop, length, and filter terminals" do
    gemini_unary(gemini_response_with_finish_reason("STOP").to_json).finish_reason.not_nil!.kind.stop?.should be_true
    gemini_unary(gemini_response_with_finish_reason("MAX_TOKENS").to_json).finish_reason.not_nil!.kind.length?.should be_true
    gemini_unary(gemini_response_with_finish_reason("SAFETY").to_json).finish_reason.not_nil!.kind.content_filter?.should be_true
  end

  it "maps each remaining documented non-error terminal to its vendor spelling" do
    {
      Crig::Providers::Gemini::FinishReason::Recitation              => "RECITATION",
      Crig::Providers::Gemini::FinishReason::Language                => "LANGUAGE",
      Crig::Providers::Gemini::FinishReason::Other                   => "OTHER",
      Crig::Providers::Gemini::FinishReason::Blocklist               => "content_filter",
      Crig::Providers::Gemini::FinishReason::ProhibitedContent       => "content_filter",
      Crig::Providers::Gemini::FinishReason::Spii                    => "content_filter",
      Crig::Providers::Gemini::FinishReason::MalformedFunctionCall   => "MALFORMED_FUNCTION_CALL",
      Crig::Providers::Gemini::FinishReason::UnexpectedToolCall      => "UNEXPECTED_TOOL_CALL",
      Crig::Providers::Gemini::FinishReason::MissingThoughtSignature => "MISSING_THOUGHT_SIGNATURE",
      Crig::Providers::Gemini::FinishReason::TooManyToolCalls        => "TOO_MANY_TOOL_CALLS",
      Crig::Providers::Gemini::FinishReason::MalformedResponse       => "MALFORMED_RESPONSE",
    }.each do |wire_reason, expected|
      normalized = Crig::Providers::Gemini::Wire::GenerateContentFields.finish(wire_reason.to_wire).not_nil!
      normalized.to_wire.should eq(expected)
    end

    gemini_unary(gemini_response_with_finish_reason("FINISH_REASON_UNSPECIFIED").to_json).finish_reason.not_nil!.to_wire.should eq("FINISH_REASON_UNSPECIFIED")
  end

  it "preserves unknown wire reasons through parsing and unary normalization" do
    reason = Crig::Providers::Gemini::FinishReason.from_json(%("FINISH_REASON_FUTURE"))
    response = gemini_response_with_finish_reason("FINISH_REASON_FUTURE")

    reason.kind.unknown?.should be_true
    reason.to_wire.should eq("FINISH_REASON_FUTURE")
    reason.to_json.should eq(%("FINISH_REASON_FUTURE"))
    # The same reason through the wire: content and usage stay intact, and the
    # terminal maps to `Other` verbatim.
    folded = gemini_unary(response.to_json)
    folded.choice.size.should eq(1)
    folded.finish_reason.not_nil!.to_wire.should eq("FINISH_REASON_FUTURE")
  end

  it "keeps streaming candidates with unknown terminals parseable" do
    stream = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "candidates":[{
        "content":{"role":"model","parts":[{"text":"done"}]},"finishReason":"FINISH_REASON_FUTURE"
      }]
    }))

    reason = stream.candidates.first.finish_reason.not_nil!
    reason.to_wire.should eq("FINISH_REASON_FUTURE")
    Crig::Providers::Gemini::Wire::GenerateContentFields.finish(reason.to_wire).not_nil!.to_wire.should eq("FINISH_REASON_FUTURE")
  end
end
