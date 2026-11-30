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

private def llama_raw_reply(body : String)
  wire = Crig::Providers::LlamaCpp.new("").config.chat(Crig::Providers::LlamaCpp::LLAMA_CPP)
  Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(body))).call(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("q").build)
end

describe "llama.cpp shared raw replies" do
  it "keeps timings beside the OpenAI-shaped raw half" do
    response = llama_raw_reply(BODY)
    raw = response.raw_response
    timings = Crig::Providers::LlamaCpp::LlamaCppExtras.from_reply("openai.chat", raw).timings || raise "timings"
    timings.cache_n.should eq(8)
    timings.predicted_n.should eq(2)
    timings.predicted_per_second.should eq(118.3)
    raw["id"].as_s.should eq("chatcmpl-abc")
    raw["system_fingerprint"].as_s.should eq("b10499-6d05498")
    raw["usage"]["prompt_tokens_details"]["cached_tokens"].as_i.should eq(8)
  end

  it "answers without timings when the server reported none" do
    body = JSON.parse(BODY)
    body.as_h.delete("timings")
    response = llama_raw_reply(body.to_json)
    Crig::Providers::LlamaCpp::LlamaCppExtras.from_reply("openai.chat", response.raw_response).timings.should be_nil
    response.choice.first.text.try(&.text).should eq("ok")
  end

  it "preserves every unmodeled raw field without a provider-specific parser" do
    value = JSON.parse(BODY)
    value.as_h["future"] = JSON.parse(%({"nested":[1,2,3]}))
    response = llama_raw_reply(value.to_json)
    response.raw_response.should eq(value)
    decoded = Crig::Providers::LlamaCpp::LlamaCppExtras.from_reply("openai.chat", response.raw_response)
    decoded.timings.try(&.cache_n).should eq(8)
  end
end
