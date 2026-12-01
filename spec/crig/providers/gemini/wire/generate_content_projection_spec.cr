require "../../../../spec_helper"

# The GenerateContent observation projector (upstream
# `GenerateContentDecoder::project`, #2502): the usage report, the finish
# reason, the prompt's block reason, the reply's identity and any in-band error
# envelope, read off the payload before normalization discards them.
private alias GenerateContentProjection = Crig::Providers::Gemini::Wire::GenerateContentProjection
private alias ObserveAttempt = Crig::Observe::AttemptObservation

private def gemini_projection_attempt(secrets : Array(String) = [] of String) : ObserveAttempt
  ObserveAttempt.new("POST", "/v1beta/models/gemini-2.5-flash:generateContent", secrets)
end

private def project_gemini(payload : String, attempt : ObserveAttempt) : Nil
  GenerateContentProjection.project(payload.to_slice, attempt.sink)
end

private def gemini_projection_usage(attempt : ObserveAttempt) : Crig::Observe::AdapterUsage
  attempt.events.find(&.kind.usage?).not_nil!.usage.not_nil!
end

private def gemini_projection_verdicts(attempt : ObserveAttempt) : Array(Crig::Observe::AdapterEvent)
  attempt.events.select(&.kind.provider?)
end

describe GenerateContentProjection do
  it "projects the usage, the verdict and the reply's identity" do
    attempt = gemini_projection_attempt
    project_gemini(%({
      "responseId": "resp-1",
      "modelVersion": "gemini-2.5-flash",
      "candidates": [{"finishReason": "STOP", "finishMessage": "done"}],
      "usageMetadata": {
        "promptTokenCount": 14,
        "candidatesTokenCount": 6,
        "totalTokenCount": 22,
        "cachedContentTokenCount": 2,
        "thoughtsTokenCount": 3,
        "toolUsePromptTokenCount": 1
      }
    }), attempt)

    usage = gemini_projection_usage(attempt)
    usage.input_tokens.should eq(14)
    usage.output_tokens.should eq(6)
    # Gemini's own total, never a sum the projection derives.
    usage.total_tokens.should eq(22)
    usage.cached_input_tokens.should eq(2)
    usage.reasoning_tokens.should eq(3)
    usage.tool_input_tokens.should eq(1)

    verdict = gemini_projection_verdicts(attempt).first
    verdict.verdict.not_nil!.finish_reason.should eq("STOP")
    verdict.verdict.not_nil!.detail.should eq("done")
    verdict.verdict.not_nil!.model.should eq("gemini-2.5-flash")
    verdict.response_id.should eq("resp-1")
    lenient = gemini_projection_attempt
    project_gemini(%({"usageMetadata":{"promptTokenCount":" 3 ","candidatesTokenCount":2.0,"totalTokenCount":"5"}}), lenient)
    gemini_projection_usage(lenient).input_tokens.should eq(3)
    gemini_projection_usage(lenient).output_tokens.should eq(2)
    gemini_projection_usage(lenient).total_tokens.should eq(5)
  end

  it "reads a blocked prompt's reason and a cleanup's usage independently" do
    attempt = gemini_projection_attempt
    # A rejected reply can still state its usage, and its candidate fields must
    # not be able to erase it.
    project_gemini(%({
      "promptFeedback": {"blockReason": "SAFETY"},
      "usageMetadata": {"promptTokenCount": 12, "totalTokenCount": 12},
      "candidates": "not a list"
    }), attempt)

    gemini_projection_usage(attempt).input_tokens.should eq(12)
    verdict = gemini_projection_verdicts(attempt).first
    verdict.verdict.not_nil!.block_reason.should eq("SAFETY")
    verdict.verdict.not_nil!.finish_reason.should be_nil
  end

  it "projects the in-band error envelope" do
    attempt = gemini_projection_attempt
    project_gemini(%({"error": {"code": 503, "message": "boom", "status": "UNAVAILABLE"}}), attempt)

    envelope = attempt.events.find(&.kind.error_envelope?).not_nil!
    envelope.code.should eq("503")
    envelope.status.should eq("UNAVAILABLE")
    envelope.message.should eq("boom")
  end

  it "scrubs every value it forwards" do
    attempt = gemini_projection_attempt(["secret-token"])
    project_gemini(%({
      "responseId": "secret-token-id",
      "modelVersion": "gemini-secret-token",
      "candidates": [{"finishReason": "STOP"}]
    }), attempt)

    serialized = attempt.events.map(&.to_json).join
    serialized.should_not contain("secret-token")
  end

  it "projects nothing from a payload it cannot read" do
    attempt = gemini_projection_attempt
    project_gemini("not json", attempt)

    attempt.events.should be_empty
  end
end
