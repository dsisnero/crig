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
    it "surfaces #{reason} as a response error" do
      error = expect_raises(Crig::ProviderError) do
        gemini_tool_protocol_response(reason, message).to_completion_response
      end

      error.kind.response?.should be_true
      error.message.to_s.should contain(reason)
      error.message.to_s.should contain(message)
    end
  end
end
