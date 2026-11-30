require "../../../../spec_helper"

# The unary `chat.completion` body and the bare-string reply, folded by the
# same decoder state machine as the stream (ported from
# `providers/openai/wire/chat/tests.rs`, upstream #2538, #2617): one turn has
# one normalization, whichever shape the provider sends it in.
describe "OpenAI Chat wire unary replies" do
  it "folds a reasoning turn like the stream of the same turn" do
    unary = %({"object":"chat.completion","id":"chatcmpl-1","model":"gpt-4.1-nano",) +
            %("choices":[{"index":0,"finish_reason":"stop",) +
            %("message":{"role":"assistant","reasoning_content":"let me think",) +
            %("content":"the answer"}}],) +
            %("usage":{"prompt_tokens":5,"completion_tokens":7,"total_tokens":12}})

    buffered = chat_unary(unary)
    stream = chat_stream([
      chat_chunk(%({"reasoning_content":"let me think"})),
      chat_chunk(%({"content":"the answer"})),
      chat_usage_chunk("stop", %({"prompt_tokens":5,"completion_tokens":7,"total_tokens":12})),
      CHAT_DONE,
    ])
    while stream.next_item
    end
    streamed = stream.finish

    # Reasoning first, then the visible text — one emitter, one order.
    chat_reasoning(buffered).size.should eq(1)
    buffered.choice.last.kind.text?.should be_true
    buffered.choice.last.text.try(&.text).should eq("the answer")
    buffered.choice.should eq(streamed.choice)
    buffered.usage.should eq(streamed.usage)
    buffered.finish_reason.should eq(streamed.finish_reason)
  end

  it "folds a text turn like the stream of the same turn" do
    unary = %({"object":"chat.completion","id":"chatcmpl-1","model":"gpt-4.1-nano",) +
            %("choices":[{"index":0,"finish_reason":"stop",) +
            %("message":{"role":"assistant","content":"pong"}}],) +
            %("usage":{"prompt_tokens":15,"completion_tokens":1,"total_tokens":16}})

    buffered = chat_unary(unary)
    stream = chat_stream([
      chat_chunk(%({"content":"pong"})),
      chat_usage_chunk("stop", %({"prompt_tokens":15,"completion_tokens":1,"total_tokens":16})),
      CHAT_DONE,
    ])
    while stream.next_item
    end
    streamed = stream.finish

    buffered.choice.should eq(streamed.choice)
    buffered.usage.should eq(streamed.usage)
    buffered.finish_reason.should eq(streamed.finish_reason)
    buffered.model.should eq("gpt-4.1-nano")
    buffered.choice.first.text.try(&.text).should eq("pong")
  end

  it "folds a tool-call turn like the stream of the same turn" do
    # The unary body delivers the call whole; the stream delivers it in
    # fragments, so equality here is the synthesis working.
    unary = %({"object":"chat.completion","id":"chatcmpl-1","model":"gpt-4.1-nano",) +
            %("choices":[{"index":0,"finish_reason":"tool_calls",) +
            %("message":{"role":"assistant","content":null,"tool_calls":[{"id":"call_1",) +
            %("type":"function","function":{"name":"ping","arguments":"{}"}}]}}],) +
            %("usage":{"prompt_tokens":20,"completion_tokens":10,"total_tokens":30}})

    buffered = chat_unary(unary)
    stream = chat_stream([
      chat_call(0, "call_1", "ping", nil),
      chat_call(0, nil, nil, "{}"),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])
    while stream.next_item
    end
    streamed = stream.finish

    calls = chat_calls(buffered)
    calls.size.should eq(1)
    calls.first.function.name.should eq("ping")
    calls.first.function.arguments.should eq(JSON.parse("{}"))
    calls.first.provider.try(&.call_id).should eq("call_1")
    chat_calls(streamed).first.function.name.should eq("ping")
    buffered.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls))
  end

  it "answers a bare string only on a dialect that sends them" do
    # Mira's gateway can answer with a bare JSON string instead of a
    # completion envelope.
    response = chat_unary(
      %("the whole answer"),
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.mira,
      name: "mira",
    )

    response.choice.first.text.try(&.text).should eq("the whole answer")
    # No metadata; a bare-string reply is a normal stop on the pinned wire.
    response.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
    response.usage.should eq(Crig::Completion::Usage.new)

    # Only the dialects measured to do it are tolerant; elsewhere a bare
    # string is unmodeled, so the provider never ended the reply.
    expect_raises(Crig::ProviderError) { chat_unary(%("the whole answer")) }
  end

  it "keeps an empty turn the provider cut short" do
    {
      "length"         => Crig::Completion::FinishReason::Kind::Length,
      "content_filter" => Crig::Completion::FinishReason::Kind::ContentFilter,
    }.each do |reason, kind|
      response = chat_unary(chat_empty_turn_body(reason))

      # The reason is the only diagnostic the caller has, and the usage is
      # what it is billed for.
      response.choice.should be_empty
      response.finish_reason.should eq(Crig::Completion::FinishReason.new(kind))
      response.usage.input_tokens.should eq(900)
      response.usage.output_tokens.should eq(32)
      response.usage.total_tokens.should eq(932)
    end
  end

  it "rejects an empty turn that ran to completion" do
    ["stop", "tool_calls", "bespoke_reason", nil].each do |reason|
      error = expect_raises(Crig::ProviderError) do
        chat_unary(chat_empty_turn_body(reason))
      end

      error.kind.response?.should be_true
      error.message.should eq("ResponseError: #{Crig::Completion::EMPTY_RESPONSE_ERROR}")
    end
  end

  it "folds a tag-less unary body carrying a message" do
    # Several gateways omit `object`; a choice carrying a whole `message`
    # rather than a `delta` is then the unary body.
    response = chat_unary(
      %({"id":"chatcmpl-1","model":"gpt-4.1-nano","choices":[{"index":0,) +
      %("finish_reason":"stop","message":{"role":"assistant","content":"no tag"}}]})
    )

    response.choice.first.text.try(&.text).should eq("no tag")
    response.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
  end

  it "keeps a chunk that carries a message beside its delta streaming" do
    # Perplexity streams a full `message` on every chunk beside its `delta`;
    # the explicit `chat.completion.chunk` tag decides, not the message.
    stream = chat_stream([
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
      %("choices":[{"index":0,"delta":{"role":"assistant","content":""},) +
      %("message":{"role":"assistant","content":""}}]}),
      chat_chunk(%({"content":"sonar"})),
      chat_finish("stop"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    response = stream.finish
    response.choice.map { |part| part.text.try(&.text) }.compact.should eq(["sonar"])
    response.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
  end
end

# One unary `chat.completion` body whose single choice is empty, ending for
# `finish_reason` (absent when nil).
private def chat_empty_turn_body(finish_reason : String?) : String
  %({"id":"chatcmpl-empty","object":"chat.completion","created":0,) +
    %("model":"gpt-4.1-nano","choices":[{"index":0,) +
    %("finish_reason":#{finish_reason.nil? ? "null" : finish_reason.to_json},) +
    %("message":{"role":"assistant","content":""}}],) +
    %("usage":{"prompt_tokens":900,"completion_tokens":32,"total_tokens":932}})
end
