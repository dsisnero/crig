require "../../spec_helper"

# Copilot fronts a shared OpenAI Chat response and may omit `object`, `created`,
# the choice `index`, and `finish_reason`; each defaults rather than failing
# (upstream `providers/copilot/tests.rs`).
describe "Copilot tolerant OpenAI Chat response decode" do
  it "decodes a response without object and created" do
    response = Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"chatcmpl-123","model":"gpt-4o",
      "choices":[{"index":0,"message":{"role":"assistant","content":"hello"},"finish_reason":"stop"}],
      "usage":{"prompt_tokens":4,"total_tokens":7}
    })))

    response.id.should eq("chatcmpl-123")
    response.object.should eq("")
    response.created.should eq(0)
    response.model.should eq("gpt-4o")
    response.choices.size.should eq(1)
  end

  it "decodes a choice without finish_reason or index" do
    response = Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"chatcmpl-claude-001","model":"claude-3.5-sonnet",
      "choices":[{"message":{"role":"assistant","content":"Here is my analysis."}}],
      "usage":{"prompt_tokens":50,"total_tokens":80}
    })))

    response.model.should eq("claude-3.5-sonnet")
    response.choices[0].finish_reason.should eq("")
    response.choices[0].index.should eq(0)
  end
end
