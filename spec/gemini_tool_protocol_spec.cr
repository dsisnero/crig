require "./spec_helper"

describe "Gemini Tool Protocol Finish Reason Errors" do
  it "keeps MalformedFunctionCall as a failing shared stop verdict" do
    json = %({
      "responseId": "resp-1",
      "candidates": [{
        "content": {"parts": [{"text": ""}], "role": "model"},
        "finishReason": "MALFORMED_FUNCTION_CALL",
        "finishMessage": "The function call was malformed"
      }],
      "usageMetadata": {"promptTokenCount": 10, "totalTokenCount": 10}
    })

    response = gemini_unary(json)
    response.finish_reason.try(&.to_wire).should eq("MALFORMED_FUNCTION_CALL")
    response.stop.kind.error?.should be_true
    response.stop.reason.should eq("Provider finish_reason: MALFORMED_FUNCTION_CALL")
    response.raw["candidates"][0]["finishMessage"].as_s.should eq("The function call was malformed")
  end

  it "does not error on normal Stop finish reason" do
    json = %({
      "responseId": "resp-2",
      "candidates": [{
        "content": {"parts": [{"text": "Hello"}], "role": "model"},
        "finishReason": "STOP",
        "finishMessage": "Finished"
      }],
      "usageMetadata": {"promptTokenCount": 10, "candidatesTokenCount": 5, "totalTokenCount": 15}
    })

    response = gemini_unary(json)
    response.raw_response.should_not be_nil
    response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end
end
