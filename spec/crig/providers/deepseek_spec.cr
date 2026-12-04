require "../../spec_helper"

private def deepseek_body(body : String) : JSON::Any
  Crig::Providers::OpenAI::Wire::Chat::DeepSeekBody.apply(JSON.parse(body))
end

module Crig::Providers::DeepSeek
  describe "the pinned Chat body finalizer" do
    it "suppresses a forced tool_choice while the request thinks" do
      body = deepseek_body(%({"model":"deepseek-v4-flash","messages":[],"tools":[],"tool_choice":"required"}))
      body.as_h.has_key?("tool_choice").should be_false
    end

    it "keeps a forced tool_choice when thinking is disabled" do
      body = deepseek_body(%({"model":"deepseek-v4-flash","messages":[],"thinking":{"type":"disabled"},"tool_choice":{"type":"function","function":{"name":"beta"}}}))
      body["tool_choice"].to_json.should contain("beta")
    end

    it "keeps the choice for the non-thinking chat model" do
      body = deepseek_body(%({"model":"deepseek-chat","messages":[],"tool_choice":{"type":"function","function":{"name":"beta"}}}))
      body["tool_choice"].to_json.should contain("beta")
    end
  end

  describe "usage with reasoning tokens" do
    it "reads reasoning and cached tokens from the wire's own fields" do
      usage = Crig::Providers::OpenAI::Wire::Chat::NativeFields.usage(JSON.parse(%({"completion_tokens":8,"prompt_tokens":10,"total_tokens":18,"completion_tokens_details":{"reasoning_tokens":5},"prompt_tokens_details":{"cached_tokens":3},"prompt_cache_hit_tokens":0,"prompt_cache_miss_tokens":10})), Crig::Providers::OpenAI::Wire::Chat::Quirks.deepseek, nil)
      usage.reasoning_tokens.should eq(5)
      usage.cached_input_tokens.should eq(3)
      usage.input_tokens.should eq(10)
      usage.output_tokens.should eq(8)
    end
  end

  describe "model constants" do
    it "defines DEEPSEEK_V4_FLASH" do
      DEEPSEEK_V4_FLASH.should eq("deepseek-v4-flash")
    end

    it "defines DEEPSEEK_V4_PRO" do
      DEEPSEEK_V4_PRO.should eq("deepseek-v4-pro")
    end
  end
end
