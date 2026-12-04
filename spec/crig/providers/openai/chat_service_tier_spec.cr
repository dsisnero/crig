require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# `completion_response_retains_service_tier` (upstream #2613): the reply's
# `service_tier` is read as the reply's own field, on the route that carries it.
describe "OpenAI Chat service_tier retention (v0.43)" do
  it "retains the reply's service tier" do
    raw = JSON.parse(%({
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
    }))

    extras = Crig::Providers::OpenAI::OpenAiExtras.from_reply("openai.chat", raw)
    extras.service_tier.should eq("priority")
    extras.system_fingerprint.should eq("fp_test")
  end
end
