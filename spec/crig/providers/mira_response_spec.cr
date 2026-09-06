require "../../spec_helper"

describe Crig::Providers::Mira::CompletionResponse do
  it "normalizes known finish reasons and preserves unknown wire reasons" do
    {
      "stop"           => Crig::Completion::FinishReason::Kind::Stop,
      "length"         => Crig::Completion::FinishReason::Kind::Length,
      "max_tokens"     => Crig::Completion::FinishReason::Kind::Length,
      "tool_calls"     => Crig::Completion::FinishReason::Kind::ToolCalls,
      "function_call"  => Crig::Completion::FinishReason::Kind::ToolCalls,
      "content_filter" => Crig::Completion::FinishReason::Kind::ContentFilter,
      "ERROR_UPSTREAM" => Crig::Completion::FinishReason::Kind::Other,
    }.each do |wire, expected_kind|
      response = Crig::Providers::Mira::CompletionResponse.from_json_value(JSON.parse(%({
        "id":"resp_123","object":"chat.completion","created":1,"model":"mira-1",
        "choices":[{"message":{"role":"assistant","content":"done"},"finish_reason":"#{wire}","index":0}]
      }))).to_crig_response

      response.finish_reason.not_nil!.kind.should eq(expected_kind)
      response.finish_reason.not_nil!.other.should eq("ERROR_UPSTREAM") if wire == "ERROR_UPSTREAM"
    end
  end

  it "preserves structured response id and model but leaves simple responses unannotated" do
    structured = Crig::Providers::Mira::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"resp_123","object":"chat.completion","created":1,"model":"mira-1",
      "choices":[{"message":{"role":"assistant","content":"done"},"finish_reason":"stop","index":0}]
    }))).to_crig_response
    simple = Crig::Providers::Mira::CompletionResponse.from_json_value(JSON.parse(%("done"))).to_crig_response

    structured.response_id.should eq("resp_123")
    structured.model.should eq("mira-1")
    simple.response_id.should be_nil
    simple.model.should be_nil
    simple.finish_reason.should be_nil
  end
end
