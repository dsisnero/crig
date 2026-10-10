require "../../../spec_helper"

BODY = %({
  "choices": [{
      "finish_reason": "stop",
      "index": 0,
      "message": { "role": "assistant", "content": "ok" }
  }],
  "created": 0,
  "id": "chatcmpl-abc",
  "model": "/models/Qwen3-1.7B-Q4_K_M.gguf",
  "object": "chat.completion",
  "system_fingerprint": "b10499-6d05498",
  "usage": { "completion_tokens": 2, "prompt_tokens": 9, "total_tokens": 11,
             "prompt_tokens_details": { "cached_tokens": 8 } },
  "timings": { "cache_n": 8, "prompt_n": 1, "prompt_ms": 6.175,
               "predicted_n": 2, "predicted_ms": 16.9,
               "predicted_per_second": 118.3 }
})

describe Crig::Providers::Llamacpp::CompletionResponse do
  it "keeps llama.cpp timings beside the OpenAI-shaped half" do
    response = Crig::Providers::Llamacpp::CompletionResponse.from_json(BODY)

    timings = response.timings.not_nil!
    timings.cache_n.should eq(8)
    timings.predicted_n.should eq(2)
    timings.predicted_per_second.should eq(118.3)

    response.id.should eq("chatcmpl-abc")
    response.system_fingerprint.should eq("b10499-6d05498")
    response.usage.not_nil!.prompt_tokens_details.not_nil!.cached_tokens.should eq(8)
  end

  it "decodes a response without timings" do
    body = JSON.parse(BODY)
    body.as_h.delete("timings")

    response = Crig::Providers::Llamacpp::CompletionResponse.from_json(body.to_json)

    response.timings.should be_nil
    response.text_response.should eq("ok")
  end

  it "round-trips the flattened fields and timings" do
    response = Crig::Providers::Llamacpp::CompletionResponse.from_json(BODY)

    value = JSON.parse(response.to_json)
    value["timings"]["cache_n"].should eq(8)
    value["system_fingerprint"].should eq("b10499-6d05498")

    round_tripped = Crig::Providers::Llamacpp::CompletionResponse.from_json(value.to_json)
    round_tripped.timings.should eq(response.timings)
  end
end
