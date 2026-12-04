require "../../spec_helper"

# Copilot fronts a shared OpenAI Chat response and may omit `object`, `created`,
# the choice `index`, and `finish_reason`; each defaults rather than failing
# (upstream `providers/copilot/tests.rs`).
describe "Copilot tolerant OpenAI Chat response decode" do
  it "decodes a response without object and created" do
    response = chat_unary(%({
      "id":"chatcmpl-123","model":"gpt-4o",
      "choices":[{"index":0,"message":{"role":"assistant","content":"hello"},"finish_reason":"stop"}],
      "usage":{"prompt_tokens":4,"total_tokens":7}
    }))

    response.origin.response_id.should eq("chatcmpl-123")
    response.origin.response_model.should eq("gpt-4o")
    response.text.should eq("hello")
    response.usage.total_tokens.should eq(7)
  end

  it "decodes a choice without finish_reason or index" do
    response = chat_unary(%({
      "id":"chatcmpl-claude-001","model":"claude-3.5-sonnet",
      "choices":[{"message":{"role":"assistant","content":"Here is my analysis."}}],
      "usage":{"prompt_tokens":50,"total_tokens":80}
    }))

    response.origin.response_model.should eq("claude-3.5-sonnet")
    response.text.should eq("Here is my analysis.")
    response.finish_reason.should be_nil
  end
end
