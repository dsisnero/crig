require "../../../../spec_helper"

# The streamed terminal record (ported from
# `providers/openai/wire/chat/tests.rs`, upstream #2538, #2617): what the
# decoder writes onto the response's `raw` is the provider's own terminal
# document, so a caller reaches every field this wire does not normalize.
# A reply the transport delivered whole (a unary body or a bare string) records
# none: the body itself is the reply's `raw`.
describe "OpenAI Chat wire streamed terminal record" do
  it "reads back as the provider record" do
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

    record = folded.raw_response
    # The provider's own accounting, byte for byte.
    record["usage"]["prompt_tokens"].as_i.should eq(15)
    record["usage"]["completion_tokens"].as_i.should eq(1)
    record["usage"]["total_tokens"].as_i.should eq(16)
    record["finish_reason"].as_s.should eq("stop")
    record["response_id"].as_s.should eq("chatcmpl-1")
    record["model"].as_s.should eq("gpt-4.1-nano-2025-04-14")

    # The provider-native fields the wire does not normalize reach the caller
    # here, which is why `raw` is the record and not the parse. They ride
    # under `additional_params`, as upstream's `StreamingCompletionResponse`
    # serializes them (a named field, not flattened).
    record["additional_params"]["service_tier"].as_s.should eq("default")
    record["additional_params"]["system_fingerprint"].as_s.should eq("fp_123")

    # And the normalized view agrees with it.
    folded.usage.input_tokens.should eq(15)
    folded.usage.output_tokens.should eq(1)
    folded.usage.total_tokens.should eq(16)
    folded.model.should eq("gpt-4.1-nano-2025-04-14")
    folded.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
  end

  it "keeps every envelope field, object included" do
    # `object` is on every chunk and must survive the record: a named field
    # would have consumed the key and dropped it while its neighbours kept.
    stream = chat_stream([
      %({"id":"chatcmpl-2","object":"chat.completion.chunk","model":"m",) +
      %("system_fingerprint":"fp_first","choices":[{"index":0,"delta":{"content":"hi"}}]}),
      %({"id":"chatcmpl-2","object":"chat.completion.done","model":"m",) +
      %("service_tier":"flex","choices":[],) +
      %("usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}}),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    record = stream.finish.raw_response
    # Fields from different chunks accumulate; the later spelling wins.
    additional = record["additional_params"]
    additional["object"].as_s.should eq("chat.completion.done")
    additional["system_fingerprint"].as_s.should eq("fp_first")
    additional["service_tier"].as_s.should eq("flex")
  end

  it "deep-merges the provider metadata of every chunk" do
    # Objects merge recursively and arrays concatenate, so a gateway that
    # reports a nested route across chunks keeps every step it took.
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

    record = stream.finish.raw_response
    provider = record["additional_params"]["provider"]
    provider["route"].as_s.should eq("b")
    provider["steps"].as_a.map(&.as_i).should eq([1, 2])
  end

  it "accumulates a primary choice's logprobs in wire order" do
    stream = chat_stream([
      %({"id":"chatcmpl-3","object":"chat.completion.chunk","model":"m",) +
      %("choices":[{"index":0,"delta":{"content":"a"},) +
      %("logprobs":{"content":[{"token":"a","logprob":-0.1}]}}]}),
      # A second candidate's logprobs are not the primary choice's.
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

    content = stream.finish.raw_response["logprobs"]["content"].as_a
    content.map { |entry| entry["token"].as_s }.should eq(["a", "b"])
  end

  it "omits what the reply never reported" do
    stream = chat_stream([
      %({"object":"chat.completion.chunk",) +
      %("choices":[{"index":0,"delta":{"content":"pong"},"finish_reason":"stop"}]}),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    record = stream.finish.raw_response
    record["finish_reason"].as_s.should eq("stop")
    record["additional_params"]["object"].as_s.should eq("chat.completion.chunk")
    record["usage"]?.should be_nil
    record["model"]?.should be_nil
    record["response_id"]?.should be_nil
    record["logprobs"]?.should be_nil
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
    folded.usage.reasoning_tokens.should eq(0)
    # Normalization drops the untrusted count; the provider's own accounting
    # is still on the record.
    folded.raw_response["usage"]["completion_tokens_details"]["reasoning_tokens"].as_i.should eq(50)
  end

  it "records no terminal document for a unary reply" do
    # The transport keeps a whole body; the decoder does not fabricate a
    # terminal record beside it.
    response = chat_unary(
      %({"object":"chat.completion","id":"chatcmpl-4","model":"m",) +
      %("choices":[{"index":0,"finish_reason":"stop",) +
      %("message":{"role":"assistant","content":"whole"}}]})
    )

    response.raw_response.raw.should be_nil
  end

  it "records no terminal document for a bare-string reply" do
    response = chat_unary(
      %("the whole answer"),
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.mira,
      name: "mira",
    )

    response.raw_response.raw.should be_nil
  end
end
