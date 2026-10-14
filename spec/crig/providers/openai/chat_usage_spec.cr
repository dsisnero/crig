require "../../../spec_helper"

# The OpenAI-compatible Chat Completions usage mapping (upstream #2631,
# `providers/openai/completion/tests.rs`).
module Crig::Providers::OpenAI
  private def self.chat_usage(json : String) : Crig::Completion::Usage
    OpenAIUsage.from_json(json).to_crig_usage
  end

  describe "OpenAI Chat Completions usage mapping" do
    it "maps cache token accounting" do
      usage = chat_usage(%({
        "prompt_tokens":500,"completion_tokens":10,"total_tokens":510,
        "prompt_tokens_details":{"cached_tokens":400,"cache_write_tokens":50}
      }))

      usage.input_tokens.should eq(500)
      usage.output_tokens.should eq(10)
      usage.cached_input_tokens.should eq(400)
      usage.cache_creation_input_tokens.should eq(50)
    end

    it "leaves absent cache counters at zero" do
      openai = chat_usage(%({
        "prompt_tokens":100,"completion_tokens":10,"total_tokens":110,
        "prompt_tokens_details":{"cached_tokens":0,"audio_tokens":0}
      }))
      openai.cached_input_tokens.should eq(0)
      openai.cache_creation_input_tokens.should eq(0)

      bare = chat_usage(%({"prompt_tokens":100,"completion_tokens":10,"total_tokens":110}))
      bare.cached_input_tokens.should eq(0)
      bare.cache_creation_input_tokens.should eq(0)
    end

    it "prefers structured cached tokens and falls back to num_cached_tokens" do
      structured = chat_usage(%({
        "prompt_tokens":10,"completion_tokens":5,"total_tokens":15,
        "num_cached_tokens":2,"prompt_tokens_details":{"cached_tokens":7}
      }))
      structured.cached_input_tokens.should eq(7)

      fallback = chat_usage(%({
        "prompt_tokens":10,"completion_tokens":5,"total_tokens":15,"num_cached_tokens":2
      }))
      fallback.cached_input_tokens.should eq(2)

      # The singular key beside the plural one (a Mistral embeddings shape)
      # must still decode.
      both_spellings = chat_usage(%({
        "completion_tokens":0,"prompt_token_details":null,"prompt_tokens":42,
        "prompt_tokens_details":null,"total_tokens":42
      }))
      both_spellings.input_tokens.should eq(42)
      both_spellings.cached_input_tokens.should eq(0)
    end

    it "counts audio tokens reported beside the prompt as input" do
      voxtral = chat_usage(%({
        "prompt_audio_seconds":0,"prompt_tokens":6,"completion_tokens":2,"total_tokens":383,
        "prompt_tokens_details":{"cached_tokens":0,"audio_tokens":375}
      }))
      voxtral.input_tokens.should eq(381)
      voxtral.output_tokens.should eq(2)
      voxtral.total_tokens.should eq(383)

      text = chat_usage(%({
        "prompt_tokens":19,"completion_tokens":2,"total_tokens":21,
        "prompt_tokens_details":{"cached_tokens":0}
      }))
      text.input_tokens.should eq(19)
    end
  end
end
