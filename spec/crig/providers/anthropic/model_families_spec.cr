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
        default_max_tokens_for_model(model).should eq(expected)
      end

      default_max_tokens_for_model("claude-unknown").should be_nil
      CompletionModel.new(Client.new("key"), "claude-unknown").with_default_max_tokens(2048).default_max_tokens.should eq(2_048_i64)
    end

    it "keeps mid-conversation system messages on the supported families only" do
      ["claude-fable-5-1", "claude-fable-5", "claude-opus-5", "claude-opus-4-8"].each do |model|
        takes_mid_conversation_system?(model).should be_true
      end

      ["claude-sonnet-5", "claude-sonnet-4-6", "claude-3-5-sonnet-latest"].each do |model|
        takes_mid_conversation_system?(model).should be_false
      end
    end
  end

  describe "model family capabilities (upstream #2632)" do
    it "exposes the Claude 5.5 model constants" do
      CLAUDE_OPUS_5_5.should eq("claude-opus-5-5")
      CLAUDE_SONNET_5_5.should eq("claude-sonnet-5-5")
    end

    it "treats the 5.5 families as 128K with mid-conversation system support" do
      [CLAUDE_OPUS_5_5, CLAUDE_SONNET_5_5].each do |model|
        default_max_tokens_for_model(model).should eq(128_000_i64)
        takes_mid_conversation_system?(model).should be_true
      end
    end

    it "flags the models that reject a forced tool choice" do
      [CLAUDE_OPUS_5_5, CLAUDE_SONNET_5_5, CLAUDE_FABLE_5_1].each do |model|
        rejects_forced_tool_choice?(model).should be_true
      end

      [CLAUDE_FABLE_5, CLAUDE_OPUS_5, CLAUDE_SONNET_5, CLAUDE_OPUS_4_8, CLAUDE_SONNET_4_6].each do |model|
        rejects_forced_tool_choice?(model).should be_false
      end
    end
  end
end
