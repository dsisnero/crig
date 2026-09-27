require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe Usage do
    it "preserves cache creation breakdown and maps accounting without double-counting thinking" do
      usage = Usage.from_json(%({
        "input_tokens":3,
        "cache_read_input_tokens":2,
        "cache_creation_input_tokens":9677,
        "cache_creation":{"ephemeral_5m_input_tokens":9677,"ephemeral_1h_input_tokens":0},
        "output_tokens":7,
        "output_tokens_details":{"thinking_tokens":4}
      }))

      usage.cache_creation.not_nil!.ephemeral_5m_input_tokens.should eq(9677_i64)
      usage.cache_creation.not_nil!.ephemeral_1h_input_tokens.should eq(0_i64)
      normalized = usage.token_usage.not_nil!
      normalized.total_tokens.should eq(9_689_i64)
      normalized.cache_creation_input_tokens.should eq(9_677_i64)
      normalized.reasoning_tokens.should eq(4_i64)
    end

    it "leaves absent cache creation breakdown unset" do
      Usage.from_json(%({"input_tokens":3,"output_tokens":7})).cache_creation.should be_nil
    end
  end
end
