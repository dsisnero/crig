require "../../../spec_helper"

private def openrouter_usage_response(usage : String) : Crig::Providers::OpenRouter::CompletionResponse
  Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
    "id":"gen-cache-test","object":"chat.completion","created":1,"model":"anthropic/claude-3.5-sonnet",
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"Hi"}}],
    "usage":#{usage}
  }))
end

describe "OpenRouter completion usage" do
  it "maps cached-input and cache-creation accounting" do
    response = openrouter_usage_response(%({
      "prompt_tokens":500,"completion_tokens":10,"total_tokens":510,
      "prompt_tokens_details":{"cached_tokens":400,"cache_write_tokens":50}
    }))

    usage = response.to_completion_response.usage
    usage.input_tokens.should eq(500)
    usage.output_tokens.should eq(10)
    usage.cached_input_tokens.should eq(400)
    usage.cache_creation_input_tokens.should eq(50)
  end

  it "leaves absent cache-accounting fields unreported" do
    response = openrouter_usage_response(%({"prompt_tokens":100,"completion_tokens":10,"total_tokens":110}))

    usage = response.to_completion_response.usage
    usage.cached_input_tokens.should be_nil
    usage.cache_creation_input_tokens.should be_nil
  end

  it "prefers reported completion tokens over inconsistent totals" do
    response = openrouter_usage_response(%({"prompt_tokens":500,"completion_tokens":10,"total_tokens":505}))

    response.to_completion_response.usage.output_tokens.should eq(10)
  end

  it "falls back to total minus prompt when completion tokens are omitted" do
    response = openrouter_usage_response(%({"prompt_tokens":100,"total_tokens":110}))

    response.to_completion_response.usage.output_tokens.should eq(10)
  end
end
