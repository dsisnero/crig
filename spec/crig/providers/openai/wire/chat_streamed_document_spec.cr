require "../../../../spec_helper"

# The document a streamed Chat reply carries (upstream
# `providers/openai/wire/chat/document.rs`): a streamed reply's `raw` is the
# `chat.completion` body a unary reply's bytes are, so a caller reaches every
# field this wire does not normalize through one reading. A reply the provider
# answered with a bare string records none.
describe "OpenAI Chat wire streamed document" do
  it "reads back as the unary body, the provider's fields included" do
    stream = chat_stream([
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,) +
      %("model":"gpt-4.1-nano-2025-04-14","system_fingerprint":"fp_123",) +
      %("choices":[{"index":0,"delta":{"role":"assistant","content":""}}]}),
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,) +
      %("model":"gpt-4.1-nano-2025-04-14","system_fingerprint":"fp_123",) +
      %("service_tier":"default",) +
      %("choices":[{"index":0,"delta":{"content":"pong"},"finish_reason":"stop"}]}),
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,) +
      %("model":"gpt-4.1-nano-2025-04-14","system_fingerprint":"fp_123",) +
      %("service_tier":"default","choices":[],) +
      %("usage":{"prompt_tokens":15,"completion_tokens":1,"total_tokens":16}}),
      CHAT_DONE,
    ])
    while stream.next_item
    end
    folded = stream.finish

    document = folded.raw_response
    # The body a unary reply is, the provider's own accounting byte for byte.
    document["object"].as_s.should eq("chat.completion")
    document["id"].as_s.should eq("chatcmpl-1")
    document["model"].as_s.should eq("gpt-4.1-nano-2025-04-14")
    document["usage"]["prompt_tokens"].as_i.should eq(15)
    document["usage"]["completion_tokens"].as_i.should eq(1)
    document["usage"]["total_tokens"].as_i.should eq(16)
    document["choices"][0]["finish_reason"].as_s.should eq("stop")
    document["choices"][0]["message"]["content"].as_s.should eq("pong")

    # The provider-native fields the wire does not normalize ride at the top
    # level, as a unary body states them.
    document["service_tier"].as_s.should eq("default")
    document["system_fingerprint"].as_s.should eq("fp_123")

    # And the normalized view agrees with it.
    folded.usage.input_tokens.should eq(15)
    folded.usage.output_tokens.should eq(1)
    folded.usage.total_tokens.should eq(16)
    folded.model.should eq("gpt-4.1-nano-2025-04-14")
    folded.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
  end

  it "keeps every envelope field, object spelled as the unary tag" do
    # `object` is on every chunk; the document states the unary spelling, and
    # every neighbour keeps the value its last chunk gave it.
    stream = chat_stream([
      %({"id":"chatcmpl-2","object":"chat.completion.chunk","model":"m",) +
      %("system_fingerprint":"fp_first","choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}]}),
      %({"id":"chatcmpl-2","object":"chat.completion.done","model":"m",) +
      %("service_tier":"flex","choices":[],) +
      %("usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}}),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    document = stream.finish.raw_response
    document["object"].as_s.should eq("chat.completion")
    document["system_fingerprint"].as_s.should eq("fp_first")
    document["service_tier"].as_s.should eq("flex")
  end

  # A provider-specific field keeps the last value its chunks stated, as the
  # unary body states one value per field.
  it "keeps a provider-specific object as its last chunk stated it" do
    stream = chat_stream([
      %({"id":"chatcmpl-2","object":"chat.completion.chunk","model":"m",) +
      %("provider":{"route":"a","steps":[1]},) +
      %("choices":[{"index":0,"delta":{"content":"a"}}]}),
      %({"id":"chatcmpl-2","object":"chat.completion.chunk","model":"m",) +
      %("provider":{"route":"b","steps":[2]},) +
      %("choices":[{"index":0,"delta":{"content":"b"},"finish_reason":"stop"}]}),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    provider = stream.finish.raw_response["provider"]
    provider["route"].as_s.should eq("b")
    provider["steps"].as_a.map(&.as_i).should eq([2])
  end

  it "appends each choice's logprobs in wire order" do
    stream = chat_stream([
      %({"id":"chatcmpl-3","object":"chat.completion.chunk","model":"m",) +
      %("choices":[{"index":0,"delta":{"content":"a"},) +
      %("logprobs":{"content":[{"token":"a","logprob":-0.1}]}}]}),
      # A second candidate keeps its own tokens, apart from the primary's.
      %({"id":"chatcmpl-3","object":"chat.completion.chunk","model":"m",) +
      %("choices":[{"index":1,"delta":{"content":"x"},) +
      %("logprobs":{"content":[{"token":"x","logprob":-9.0}]}}]}),
      %({"id":"chatcmpl-3","object":"chat.completion.chunk","model":"m",) +
      %("choices":[{"index":0,"delta":{"content":"b"},) +
      %("logprobs":{"content":[{"token":"b","logprob":-0.2}]},"finish_reason":"stop"}]}),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    choices = stream.finish.raw_response["choices"].as_a
    choices[0]["logprobs"]["content"].as_a.map { |entry| entry["token"].as_s }.should eq(["a", "b"])
    choices[1]["logprobs"]["content"].as_a.map { |entry| entry["token"].as_s }.should eq(["x"])
  end

  it "states only what the reply reported" do
    stream = chat_stream([
      %({"object":"chat.completion.chunk",) +
      %("choices":[{"index":0,"delta":{"content":"pong"},"finish_reason":"stop"}]}),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    document = stream.finish.raw_response
    document["object"].as_s.should eq("chat.completion")
    document["choices"][0]["finish_reason"].as_s.should eq("stop")
    document["usage"]?.should be_nil
    document["model"]?.should be_nil
    document["id"]?.should be_nil
    document["choices"][0]["logprobs"]?.should be_nil
  end

  it "reports a dialect's reasoning count when it can be trusted" do
    stream = chat_stream([
      %({"object":"chat.completion.chunk",) +
      %("choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}],) +
      %("usage":{"prompt_tokens":2,"completion_tokens":10,"total_tokens":12,) +
      %("completion_tokens_details":{"reasoning_tokens":50}}}),
      CHAT_DONE,
    ])

    stream.finish.usage.reasoning_tokens.should eq(50)
  end

  it "leaves a dialect's untrusted reasoning count unreported" do
    stream = chat_stream([
      %({"object":"chat.completion.chunk",) +
      %("choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}],) +
      %("usage":{"prompt_tokens":2,"completion_tokens":10,"total_tokens":12,) +
      %("completion_tokens_details":{"reasoning_tokens":50}}}),
      CHAT_DONE,
    ], quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.doubleword)

    folded = stream.finish
    folded.usage.reasoning_tokens.should be_nil
    # Normalization drops the untrusted count from the view; the provider's own
    # accounting is still what the document states.
    folded.raw_response["usage"]["completion_tokens_details"]["reasoning_tokens"].as_i.should eq(50)
  end

  it "rebuilds the body a unary frame states, as sent" do
    body = %({"object":"chat.completion","id":"chatcmpl-4","model":"m",) +
           %("choices":[{"index":0,"finish_reason":"stop",) +
           %("message":{"role":"assistant","content":"whole"}}]})
    response = chat_unary(body)

    response.raw_response.should eq(JSON.parse(body))
  end

  it "records no document for a bare-string reply" do
    response = chat_unary(
      %("the whole answer"),
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.mira,
      name: "mira",
    )

    response.raw_response.raw.should be_nil
  end
end
