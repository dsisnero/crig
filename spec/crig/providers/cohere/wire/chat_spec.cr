require "../../../../spec_helper"

# Cohere's native chat wire (pinned `providers/cohere/chat.rs::NativeChat`):
# `POST /v2/chat` with the provider's bearer credential, one prepared body for both
# modes, and a decoder that folds the reply into the turn. Driven from the
# recorded bytes upstream records, with no socket.
#
# Both modes are wired: the streamed body is the unary body plus `stream`, framed
# as SSE, and `ChatDecoder`'s SSE half (`providers/cohere/streaming.rs`) folds
# it, so the recorded unary and streamed shapes of one turn agree.
private alias ChatWire = Crig::Providers::Cohere::NativeChat
private alias ChatConfig = Crig::Providers::Cohere::CohereConfig

# `crates/rig-cassette/fixtures/cassettes/cohere/agent/
# max_tokens_sets_max_tokens_finish_reason.yaml`'s request, verbatim.
COHERE_RECORDED_REQUEST = %({"max_tokens":4,"messages":[{"content":[{"text":"Write a detailed fifty-word description of the ocean.","type":"text"}],"role":"user"}],"model":"command-a-03-2025"})

# That cassette's reply, byte for byte.
COHERE_UNARY_BODY = %({"finish_reason":"MAX_TOKENS","id":"20ae3cc4-46d2-4e78-8566-83649fbfc218","message":{"content":[{"text":"The ocean,","type":"text"}],"role":"assistant"},"usage":{"billed_units":{"input_tokens":11,"output_tokens":3},"cached_tokens":448,"tokens":{"input_tokens":506,"output_tokens":4}}})

# The same turn as a stream, verbatim from
# `crates/rig-cassette/fixtures/cassettes/cohere/streaming/streaming_smoke.yaml`
# (`message-start` carrying the id, an empty `content-start`, `content-delta`
# text fragments, `content-end`, then `message-end` with usage and finish
# reason), carrying the unary reply's id, text, usage and finish reason.
COHERE_STREAM_BODY = "event: message-start\n" +
                     %(data: {"delta":{"message":{"citations":[],"content":[],"role":"assistant","tool_calls":[],"tool_plan":""}},"id":"20ae3cc4-46d2-4e78-8566-83649fbfc218","type":"message-start"}) +
                     "\n\n" +
                     "event: content-start\n" +
                     %(data: {"delta":{"message":{"content":{"text":"","type":"text"}}},"index":0,"type":"content-start"}) +
                     "\n\n" +
                     "event: content-delta\n" +
                     %(data: {"delta":{"message":{"content":{"text":"The ocean"}}},"index":0,"type":"content-delta"}) +
                     "\n\n" +
                     "event: content-delta\n" +
                     %(data: {"delta":{"message":{"content":{"text":","}}},"index":0,"type":"content-delta"}) +
                     "\n\n" +
                     "event: content-end\n" +
                     %(data: {"index":0,"type":"content-end"}) +
                     "\n\n" +
                     "event: message-end\n" +
                     %(data: {"delta":{"finish_reason":"MAX_TOKENS","usage":{"billed_units":{"input_tokens":11,"output_tokens":3},"cached_tokens":448,"tokens":{"input_tokens":506,"output_tokens":4}}},"type":"message-end"}) +
                     "\n\n" +
                     "data: [DONE]\n\n"

# The `data:` payload of each event in an SSE body, which is what a transport's
# framer hands a decoder.
private def cohere_sse_frames(body : String) : Array(String)
  body.split("\n\n").compact_map do |event|
    data = event.lines.compact_map do |line|
      line.starts_with?("data: ") ? line.lchop("data: ") : nil
    end.join("\n")
    data.empty? ? nil : data
  end
end

# Fold a recorded SSE body the way the driver reads a stream.
private def cohere_stream(
  body : String,
  wire : ChatWire = cohere_chat_wire,
  request : Crig::Completion::Request::CompletionRequest = cohere_recorded_request,
)
  frames = cohere_sse_frames(body).map { |data| Crig::HttpClient::WireFrame.text(data) }
  Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames)).stream(request)
end

private def cohere_chat_wire(
  config : ChatConfig = ChatConfig.new("cohere-test-key"),
  model : String = "command-a-03-2025",
) : ChatWire
  ChatWire.new(config, model)
end

private def cohere_recorded_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.user("Write a detailed fifty-word description of the ocean."),
    ],
    max_tokens: 4_i64,
  )
end

private def cohere_fold(
  body : String,
  wire : ChatWire = cohere_chat_wire,
  request : Crig::Completion::Request::CompletionRequest = cohere_recorded_request,
) : Crig::Completion::CompletionResponse(JSON::Any)
  transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
  Crig::Driver::Model.new(wire, transport).call(request)
end

describe Crig::Providers::Cohere::NativeChat do
  # upstream `the_mode_is_the_only_difference_between_the_two_requests`
  it "addresses the chat route the way every Cohere route is" do
    encoded = cohere_chat_wire.encode(cohere_recorded_request, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("POST")
    encoded.request.resource.should eq("/v2/chat")
    encoded.request.headers["Authorization"].should eq("Bearer cohere-test-key")
    encoded.request.headers["Content-Type"].should eq("application/json")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
    encoded.route.should eq("/v2/chat")
    # Cohere reports no documented request id: `x-debug-trace-id` is a trace
    # handle, not a request id, so the normalized id stays unset by design.
    encoded.request_id_header.should eq("x-debug-trace-id")
    cohere_chat_wire.describe.name.should eq("cohere")
    cohere_chat_wire.describe.model.should eq("command-a-03-2025")
  end

  it "builds the body the recording carries" do
    encoded = cohere_chat_wire.encode(cohere_recorded_request, Crig::Wire::Mode::Unary)

    JSON.parse(String.new(encoded.body.bytes.not_nil!)).should eq(JSON.parse(COHERE_RECORDED_REQUEST))
  end

  it "asks for a stream and frames it as one, and the unary request does not" do
    unary = cohere_chat_wire.encode(cohere_recorded_request, Crig::Wire::Mode::Unary)
    unary.framing.should eq(Crig::HttpClient::Framing::Whole)
    JSON.parse(String.new(unary.body.bytes.not_nil!)).as_h.has_key?("stream").should be_false

    streamed = cohere_chat_wire.encode(cohere_recorded_request, Crig::Wire::Mode::Streaming)
    streamed.framing.should eq(Crig::HttpClient::Framing::Sse)
    body = JSON.parse(String.new(streamed.body.bytes.not_nil!))
    body["stream"].as_bool.should be_true
    # The streamed body is the unary body plus the flag.
    body.as_h.reject { |key, _| key == "stream" }.should eq(
      JSON.parse(COHERE_RECORDED_REQUEST).as_h
    )
  end

  it "folds the recorded reply into the turn" do
    response = cohere_fold(COHERE_UNARY_BODY)

    response.choice.first.text.not_nil!.text.should eq("The ocean,")
    # The reply's `tokens` block bills the turn; `billed_units` is the fallback.
    response.usage.input_tokens.should eq(506)
    response.usage.output_tokens.should eq(4)
    response.usage.cached_input_tokens.should eq(448)
    response.response_id.should eq("20ae3cc4-46d2-4e78-8566-83649fbfc218")
    response.finish_reason.try(&.kind.length?).should be_true
    response.provider.should eq("cohere")
  end

  it "folds a tool-call reply into calls the turn may replay" do
    body = %({"finish_reason":"TOOL_CALL","id":"reply-call","message":{"content":[],"role":"assistant","tool_calls":[{"id":"call_1","type":"function","function":{"name":"add","arguments":"{\\"a\\":1}"}}]},"usage":{"billed_units":{"input_tokens":2,"output_tokens":1}}})

    response = cohere_fold(body)

    calls = response.choice.compact_map { |part| part.kind.tool_call? ? part.tool_call : nil }
    calls.size.should eq(1)
    calls[0].function.name.should eq("add")
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
    response.finish_reason.try(&.kind.tool_calls?).should be_true
  end

  it "sends no credential sentinel from a reloaded configuration" do
    key = "cohere-live-do-not-leak"
    reloaded = ChatConfig.from_json(ChatConfig.new(key).to_json)
    encoded = cohere_chat_wire(config: reloaded).encode(cohere_recorded_request, Crig::Wire::Mode::Unary)

    encoded.request.headers["Authorization"].should eq("Bearer ")
    encoded.request.headers["Authorization"].should_not contain("redacted")
  end

  # upstream `a_unary_reply_and_a_streamed_reply_fold_to_the_same_turn`
  it "folds the same turn identically whether it was buffered or streamed" do
    buffered = cohere_fold(COHERE_UNARY_BODY)
    stream = cohere_stream(COHERE_STREAM_BODY)
    while stream.next_item
    end
    streamed = stream.finish

    streamed.choice.should eq(buffered.choice)
    streamed.usage.should eq(buffered.usage)
    streamed.finish_reason.should eq(buffered.finish_reason)
    streamed.response_id.should eq(buffered.response_id)

    streamed.choice.first.text.not_nil!.text.should eq("The ocean,")
    streamed.usage.input_tokens.should eq(506)
    streamed.usage.output_tokens.should eq(4)
    streamed.usage.cached_input_tokens.should eq(448)
    streamed.finish_reason.try(&.kind.length?).should be_true
  end

  it "folds a streamed tool call from its fragments" do
    body = <<-SSE
    event: message-start
    data: {"delta":{"message":{"content":[],"tool_calls":[]}},"id":"reply-call","type":"message-start"}

    event: tool-call-start
    data: {"delta":{"message":{"tool_calls":{"id":"call_1","type":"function","function":{"name":"add","arguments":""}}}},"index":0,"type":"tool-call-start"}

    event: tool-call-delta
    data: {"delta":{"message":{"tool_calls":{"function":{"arguments":"{\\"a\\":"}}}},"index":0,"type":"tool-call-delta"}

    event: tool-call-delta
    data: {"delta":{"message":{"tool_calls":{"function":{"arguments":"1}"}}}},"index":0,"type":"tool-call-delta"}

    event: tool-call-end
    data: {"index":0,"type":"tool-call-end"}

    event: message-end
    data: {"delta":{"finish_reason":"TOOL_CALL","usage":{"billed_units":{"input_tokens":2,"output_tokens":1}}},"type":"message-end"}

    data: [DONE]

    SSE

    stream = cohere_stream(body)
    while stream.next_item
    end
    finish = stream.finish

    calls = finish.choice.compact_map { |part| part.kind.tool_call? ? part.tool_call : nil }
    calls.size.should eq(1)
    calls[0].id.wire.should eq("call_1")
    calls[0].id.local?.should be_false
    calls[0].function.name.should eq("add")
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
    finish.finish_reason.try(&.kind.tool_calls?).should be_true
  end

  # Pinned `ChatDecoder::stop` drops malformed native replay items while the
  # core call retains its raw argument text for diagnostic tool feedback.
  it "keeps malformed raw arguments without a replayable native item" do
    body = <<-SSE
    event: message-start
    data: {"delta":{"message":{"content":[]}},"id":"reply-broken-call","type":"message-start"}

    event: content-start
    data: {"delta":{"message":{"content":{"text":""}}},"index":0,"type":"content-start"}

    event: content-delta
    data: {"delta":{"message":{"content":{"text":"calling"}}},"index":0,"type":"content-delta"}

    event: tool-call-start
    data: {"delta":{"message":{"tool_calls":{"id":"call_broken","type":"function","function":{"name":"add","arguments":""}}}},"index":0,"type":"tool-call-start"}

    event: tool-call-delta
    data: {"delta":{"message":{"tool_calls":{"function":{"arguments":"{\\"a\\":"}}}},"index":0,"type":"tool-call-delta"}

    event: tool-call-end
    data: {"index":0,"type":"tool-call-end"}

    event: message-end
    data: {"delta":{"finish_reason":"TOOL_CALL","usage":{"tokens":{"input_tokens":2,"output_tokens":1}}},"type":"message-end"}

    data: [DONE]

    SSE

    stream = cohere_stream(body)
    while stream.next_item
    end
    finish = stream.finish

    calls = finish.tool_calls
    calls.size.should eq(1)
    calls.first.function.invalid_arguments.should eq(%({"a":))
    calls.first.native.should be_nil
    finish.response_id.should eq("reply-broken-call")
  end

  # upstream: a `tool-call-start` missing its id, its function, the function's
  # name, or its arguments opens no call at all, and the fragments after it have
  # nothing to extend.
  it "assigns a local identity to a named call without a provider id" do
    body = <<-SSE
    event: message-start
    data: {"delta":{"message":{"content":[]}},"id":"reply-nameless","type":"message-start"}

    event: tool-call-start
    data: {"delta":{"message":{"tool_calls":{"function":{"name":"add","arguments":""}}}},"index":0,"type":"tool-call-start"}

    event: tool-call-delta
    data: {"delta":{"message":{"tool_calls":{"function":{"arguments":"{\\"a\\":1}"}}}},"index":0,"type":"tool-call-delta"}

    event: tool-call-end
    data: {"index":0,"type":"tool-call-end"}

    event: message-end
    data: {"delta":{"finish_reason":"TOOL_CALL","usage":{"tokens":{"input_tokens":2,"output_tokens":1}}},"type":"message-end"}

    data: [DONE]

    SSE

    stream = cohere_stream(body)
    while stream.next_item
    end
    finish = stream.finish

    finish.tool_calls.size.should eq(1)
    finish.tool_calls.first.id.local?.should be_true
    finish.tool_calls.first.function.arguments_value.should eq(JSON.parse(%({"a":1})))
    finish.response_id.should eq("reply-nameless")
  end

  # The core origin filters an empty reply id, so the normalized turn
  # reports no id rather than an empty one.
  it "normalizes an empty provider response id to absent" do
    response = cohere_fold(
      %({"finish_reason":"COMPLETE","id":"","message":{"content":[{"text":"hi","type":"text"}],"role":"assistant"}})
    )

    response.response_id.should be_nil
  end

  it "fails a stream that stops without the provider's end" do
    body = <<-SSE
    event: message-start
    data: {"delta":{"message":{"content":[]}},"id":"reply-cut","type":"message-start"}

    event: content-start
    data: {"delta":{"message":{"content":{"text":""}}},"index":0,"type":"content-start"}

    event: content-delta
    data: {"delta":{"message":{"content":{"text":"cut"}}},"index":0,"type":"content-delta"}

    SSE

    stream = cohere_stream(body)
    expect_raises(Crig::ProviderError) do
      while stream.next_item
      end
    end
  end
end
