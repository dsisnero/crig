require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "model family defaults (upstream #2530)" do
    it "exposes the Claude 5 and Opus 4.8 model constants" do
      CLAUDE_FABLE_5_1.should eq("claude-fable-5-1")
      CLAUDE_FABLE_5.should eq("claude-fable-5")
      CLAUDE_OPUS_5.should eq("claude-opus-5")
      CLAUDE_SONNET_5.should eq("claude-sonnet-5")
      CLAUDE_OPUS_4_8.should eq("claude-opus-4-8")
    end

    it "returns the published default max_tokens for the current families" do
      {
        CLAUDE_FABLE_5_1  => 128_000_i64,
        CLAUDE_FABLE_5    => 128_000_i64,
        CLAUDE_OPUS_5     => 128_000_i64,
        CLAUDE_SONNET_5   => 128_000_i64,
        CLAUDE_OPUS_4_8   => 128_000_i64,
        CLAUDE_OPUS_4_7   => 128_000_i64,
        CLAUDE_OPUS_4_6   => 128_000_i64,
        CLAUDE_SONNET_4_6 => 128_000_i64,
        CLAUDE_HAIKU_4_5  => 64_000_i64,
      }.each do |model, expected|
        calculate_max_tokens(model).should eq(expected)
      end

      calculate_max_tokens("claude-unknown").should be_nil
      calculate_max_tokens_custom("claude-unknown").should eq(2_048_i64)
    end

    it "keeps mid-conversation system messages on the supported families only" do
      ["claude-fable-5-1", "claude-fable-5", "claude-opus-5", "claude-opus-4-8"].each do |model|
        supports_mid_conversation_system_messages?(model).should be_true
      end

      ["claude-sonnet-5", "claude-sonnet-4-6", "claude-3-5-sonnet-latest"].each do |model|
        supports_mid_conversation_system_messages?(model).should be_false
      end
    end
  end
end
