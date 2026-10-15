require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# `completion_response_retains_service_tier` (upstream #2613).
describe "OpenAI Chat service_tier retention (v0.43)" do
  it "retains the reply's service tier" do
    response = Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(JSON.parse(%({
      "id": "chatcmpl-tier",
      "object": "chat.completion",
      "created": 0,
      "model": "gpt-4o",
      "system_fingerprint": "fp_test",
      "service_tier": "priority",
      "choices": [{
        "index": 0,
        "message": {"role": "assistant", "content": "ok"},
        "finish_reason": "stop"
      }]
    })))

    response.service_tier.should eq("priority")
  end
end
