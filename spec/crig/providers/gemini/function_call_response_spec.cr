require "../../../spec_helper"

private def gemini_function_call_response(id : String? = nil) : Crig::Providers::Gemini::GenerateContentResponse
  call_id = id ? %(,"id":#{id.to_json}) : ""
  Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
    "responseId":"resp-tool","candidates":[{
      "content":{"role":"model","parts":[{"functionCall":{"name":"get_weather","args":{"city":"Paris"}#{call_id}}}]},
      "finishReason":"STOP"
    }]
  }))
end

describe "Gemini function-call responses" do
  it "preserves the provider correlation ID on normalized tool calls" do
    tool_call = gemini_function_call_response("call-123").to_completion_response.choice.first.tool_call.not_nil!

    tool_call.id.should eq("call-123")
    tool_call.provider.not_nil!.call_id.should eq("call-123")
  end

  it "upgrades a STOP terminal with function calls to tool_calls" do
    gemini_function_call_response.to_completion_response.finish_reason.not_nil!.kind.tool_calls?.should be_true
  end
end
