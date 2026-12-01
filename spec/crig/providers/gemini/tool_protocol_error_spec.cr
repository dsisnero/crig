require "../../../spec_helper"

private def gemini_tool_protocol_response(reason : String, message : String)
  Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
    "responseId":"resp_tool_protocol_error","candidates":[{
      "content":{"role":"model","parts":[{"functionCall":{"name":"default_api","args":{"x":1}}}]},
      "finishReason":#{reason.to_json},"finishMessage":#{message.to_json}
    }]
  }))
end

describe "Gemini tool protocol terminals" do
  {
    "MALFORMED_FUNCTION_CALL"   => "malformed function call: default_api",
    "UNEXPECTED_TOOL_CALL"      => "unexpected tool call: default_api",
    "MISSING_THOUGHT_SIGNATURE" => "missing thought signature for tool call",
    "TOO_MANY_TOOL_CALLS"       => "too many tool calls in response",
    "MALFORMED_RESPONSE"        => "malformed response from provider",
  }.each do |reason, message|
    it "preserves #{reason} and its provider detail under the shared terminal policy" do
      response = gemini_unary(gemini_tool_protocol_response(reason, message).to_json)
      response.finish_reason.try(&.kind.other?).should be_true
      response.finish_reason.try(&.to_wire).should eq(reason)
      response.raw["candidates"][0]["finishMessage"].as_s.should eq(message)
      response.stop.kind.error?.should be_true
      response.stop.reason.should eq("Provider finish_reason: #{reason}")
    end
  end
end
