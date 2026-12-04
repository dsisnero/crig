require "./spec_helper"

describe "OpenRouter cache token usage" do
  it "maps the reply's cache counters onto the canonical usage" do
    json = %({
      "prompt_tokens": 10,
      "completion_tokens": 20,
      "total_tokens": 30,
      "prompt_tokens_details": {
        "cached_tokens": 5,
        "cache_write_tokens": 3
      }
    })
    usage = Crig::Providers::OpenAI::Wire::Chat::NativeFields.usage(
      JSON.parse(json),
      Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      nil,
    )
    usage.cached_input_tokens.should eq(5)
    usage.cache_creation_input_tokens.should eq(3)
    usage.tool_use_prompt_tokens.should be_nil
  end

  it "leaves cache counters absent when the reply states none" do
    usage = Crig::Providers::OpenAI::Wire::Chat::NativeFields.usage(
      JSON.parse(%({"prompt_tokens": 10, "completion_tokens": 20, "total_tokens": 30})),
      Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      nil,
    )
    usage.cached_input_tokens.should be_nil
    usage.cache_creation_input_tokens.should be_nil
  end
end

describe "OpenRouter Gemini model role" do
  it "reads a `model`-role reply as the assistant's answer" do
    response = chat_unary(
      %({"id":"gen-gemini","object":"chat.completion","created":1,"model":"google/gemini-2.5-pro","choices":[{"index":0,"message":{"role":"model","content":"Hello from Gemini"},"finish_reason":"stop"}]}),
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      name: "openrouter",
    )
    response.text.should eq("Hello from Gemini")
  end

  it "still reads an assistant-role reply" do
    response = chat_unary(
      %({"id":"gen-a","object":"chat.completion","created":1,"model":"openai/gpt-4o","choices":[{"index":0,"message":{"role":"assistant","content":"Hello"},"finish_reason":"stop"}]}),
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      name: "openrouter",
    )
    response.text.should eq("Hello")
  end
end
