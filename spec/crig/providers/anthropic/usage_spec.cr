require "../../../support/anthropic_native"

module Crig::Providers::Anthropic
  describe "native usage and reply extras" do
    it "preserves cache creation breakdown without double-counting thinking" do
      raw = JSON.parse(%({"usage":{"input_tokens":3,"cache_read_input_tokens":2,"cache_creation_input_tokens":9677,"cache_creation":{"ephemeral_5m_input_tokens":9677,"ephemeral_1h_input_tokens":0},"output_tokens":7,"output_tokens_details":{"thinking_tokens":4}}}))
      response = AnthropicNative.decode([] of JSON::Any, extras: raw)
      split = AnthropicExtras.from_reply("anthropic.messages", response.raw).cache_creation.not_nil!
      split.ephemeral_5m_input_tokens.should eq(9677_i64)
      split.ephemeral_1h_input_tokens.should eq(0_i64)
      response.usage.total_tokens.should eq(9689_i64)
      response.usage.cache_creation_input_tokens.should eq(9677_i64)
      response.usage.reasoning_tokens.should eq(4_i64)
    end

    it "leaves absent cache creation breakdown unset" do
      response = AnthropicNative.decode([] of JSON::Any)
      AnthropicExtras.from_reply("anthropic.messages", response.raw).cache_creation.should be_nil
    end
  end
end
