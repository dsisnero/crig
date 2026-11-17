require "../../../../spec_helper"

# The Messages wire (upstream `providers/anthropic/wire.rs::Messages`, #2538,
# #2548): `POST {base_url}/v1/messages` with the provider's own headers, one
# typed body shared by both modes, and a decoder that folds the reply into the
# turn. Driven from recorded bytes and no socket, as upstream's
# `providers/anthropic/wire/tests.rs` does.
#
# Both modes are wired: a streamed request asks for `stream: true` and is framed
# as SSE, and the SSE half of `MessagesDecoder` (upstream
# `providers/anthropic/streaming.rs`) folds it, so the recorded buffered and
# streamed shapes of one turn agree.
private alias MessagesWire = Crig::Providers::Anthropic::Wire::Messages
private alias MessagesConfig = Crig::Providers::Anthropic::AnthropicConfig
private alias MessagesDialects = Crig::Providers::Anthropic::Wire::Dialects

# `raw_completion_parity_matrix/text_turn_parity.yaml`'s reply body, verbatim.
MESSAGES_UNARY_BODY = %({"content":[{"text":"parity probe","type":"text"}],"id":"msg_REDACTED_1","model":"claude-haiku-4-5-20251001","role":"assistant","stop_details":null,"stop_reason":"end_turn","stop_sequence":null,"type":"message","usage":{"cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"inference_geo":"not_available","input_tokens":14,"output_tokens":6,"service_tier":"standard"}})

# `raw_completion_parity_matrix/streamed_text_turn_parity.yaml`'s reply body,
# verbatim (an SSE body; `messages_sse_frames` splits it into its `data:`
# payloads the way a transport's framer would).
MESSAGES_STREAMED_BODY = "event: message_start\n" +
                         %(data: {"message":{"content":[],"id":"msg_REDACTED_1","model":"claude-haiku-4-5-20251001","role":"assistant","stop_details":null,"stop_reason":null,"stop_sequence":null,"type":"message","usage":{"cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"inference_geo":"not_available","input_tokens":14,"output_tokens":1,"service_tier":"standard"}},"type":"message_start"}) +
                         "\n\nevent: content_block_start\n" +
                         %(data: {"content_block":{"text":"","type":"text"},"index":0,"type":"content_block_start"}) +
                         "\n\nevent: ping\ndata: {\"type\":\"ping\"}\n\n" +
                         "event: content_block_delta\n" +
                         %(data: {"delta":{"text":"p","type":"text_delta"},"index":0,"type":"content_block_delta"}) +
                         "\n\nevent: content_block_delta\n" +
                         %(data: {"delta":{"text":"arity probe","type":"text_delta"},"index":0,"type":"content_block_delta"}) +
                         "\n\nevent: content_block_stop\n" +
                         %(data: {"index":0,"type":"content_block_stop"}) +
                         "\n\nevent: message_delta\n" +
                         %(data: {"delta":{"stop_details":null,"stop_reason":"end_turn","stop_sequence":null},"type":"message_delta","usage":{"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"input_tokens":14,"output_tokens":6}}) +
                         "\n\nevent: message_stop\n" +
                         %(data: {"type":"message_stop"}) +
                         "\n\n"

# The `data:` payload of each event in an SSE body, which is what a transport's
# framer hands a decoder.
private def messages_sse_frames(body : String) : Array(String)
  body.split("\n\n").compact_map do |event|
    data = event.lines.compact_map do |line|
      line.starts_with?("data: ") ? line.lchop("data: ") : nil
    end.join("\n")
    data.empty? ? nil : data
  end
end

private def messages_wire(key : String = "sk-test", model : String = "claude-haiku-4-5") : MessagesWire
  MessagesWire.new(MessagesConfig.new(key), model)
end

private def messages_request(max_tokens : Int32? = 32) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("Reply with exactly: parity probe")],
    max_tokens: max_tokens,
  )
end

# Encode one request and read it back the way the transport would.
private def messages_encode(
  wire : MessagesWire,
  request : Crig::Completion::Request::CompletionRequest = messages_request,
  mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary,
) : Crig::Wire::Encoded
  wire.encode(request, mode)
end

# Fold one reply body through the wire's own decoder, in the mode the driver
# would have read it in.
private def messages_fold(
  body : String,
  wire : MessagesWire = messages_wire,
) : Crig::Completion::CompletionResponse(JSON::Any)
  transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
  Crig::Driver::Model.new(wire, transport).call(messages_request)
end

# Fold a recorded SSE body the way the driver reads a stream.
private def messages_stream(
  body : String,
  wire : MessagesWire = messages_wire,
)
  frames = messages_sse_frames(body).map { |data| Crig::HttpClient::WireFrame.text(data) }
  transport = WireSpecStreamTransport.new(frames)
  Crig::Driver::Model.new(wire, transport).stream(messages_request)
end

describe Crig::Providers::Anthropic::Wire::Messages do
  it "carries the key, the version and the endpoint" do
    encoded = messages_encode(messages_wire)

    encoded.request.method.should eq("POST")
    encoded.request.resource.should eq("/v1/messages")
    encoded.request.headers["x-api-key"].should eq("sk-test")
    encoded.request.headers["anthropic-version"].should eq(Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST)
    encoded.request.headers["Content-Type"].should eq("application/json")
    encoded.request.headers.has_key?("anthropic-beta").should be_false
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
    encoded.request_id_header.should eq("request-id")
    encoded.route.should eq("/v1/messages")
  end

  it "sends the betas a configuration requested, joined" do
    wire = MessagesWire.new(
      MessagesConfig.new("sk-test").with_beta("a").with_beta("b"),
      "claude-haiku-4-5",
    )

    messages_encode(wire).request.headers["anthropic-beta"].should eq("a,b")
  end

  it "addresses a gateway's own endpoint and name" do
    wire = MessagesWire.new(
      MessagesConfig.with_dialect("gateway-key", MessagesDialects::MINIMAX),
      "MiniMax-M2.7",
    )
    encoded = messages_encode(wire)

    encoded.request.resource.should eq("/anthropic/v1/messages")
    encoded.request.headers["x-api-key"].should eq("gateway-key")
    wire.describe.name.should eq("minimax")
  end

  it "defaults max_tokens from the dialect and refuses a model without one" do
    encoded = messages_encode(messages_wire, messages_request(max_tokens: nil))
    body = JSON.parse(String.new(encoded.body.bytes.not_nil!))

    # Anthropic's published limit for the model, which the request never named.
    body["max_tokens"].as_i.should eq(64_000)
    body["model"].as_s.should eq("claude-haiku-4-5")

    # A model with no published limit and no caller value cannot encode: the
    # API requires the field.
    error = expect_raises(Crig::EncodeError) do
      messages_encode(messages_wire(model: "some-unknown-model"), messages_request(max_tokens: nil))
    end
    error.message.to_s.should contain("max_tokens")
  end

  it "describes the model and the capabilities the dialect states" do
    descriptor = messages_wire.describe

    descriptor.name.should eq("anthropic")
    descriptor.model.should eq("claude-haiku-4-5")
    # Constrained output decoding does not suppress strict tool calls.
    descriptor.capabilities.completion.composes_native_output_with_tools?.should be_true
    # Haiku 4.5 takes a forced tool choice; the models that refuse one say so.
    descriptor.capabilities.completion.rejects_forced_tool_choice?.should be_false
    MessagesWire.new(MessagesConfig.new("sk-test"), "claude-opus-5-5")
      .describe.capabilities.completion.rejects_forced_tool_choice?.should be_true
  end

  it "asks for a stream and frames it as one, and the unary request does not" do
    unary = messages_encode(messages_wire)
    unary.framing.should eq(Crig::HttpClient::Framing::Whole)
    JSON.parse(String.new(unary.body.bytes.not_nil!)).as_h.has_key?("stream").should be_false

    streamed = messages_encode(messages_wire, messages_request, Crig::Wire::Mode::Streaming)
    streamed.framing.should eq(Crig::HttpClient::Framing::Sse)
    JSON.parse(String.new(streamed.body.bytes.not_nil!))["stream"].as_bool.should be_true
  end

  it "defaults a streamed request's tool_choice to auto only when tools are present" do
    without_tools = messages_encode(messages_wire, messages_request, Crig::Wire::Mode::Streaming)
    JSON.parse(String.new(without_tools.body.bytes.not_nil!)).as_h.has_key?("tool_choice").should be_false
  end

  it "folds a buffered reply into the turn" do
    response = messages_fold(MESSAGES_UNARY_BODY)

    response.choice.first.text.not_nil!.text.should eq("parity probe")
    response.usage.input_tokens.should eq(14)
    response.usage.output_tokens.should eq(6)
    response.model.should eq("claude-haiku-4-5-20251001")
    response.message_id.should eq("msg_REDACTED_1")
    response.finish_reason.try(&.kind.stop?).should be_true
    response.provider.should eq("anthropic")
  end

  it "takes the options a caller asks for" do
    wire = messages_wire
      .with_default_max_tokens(1_024)
      .with_prompt_caching
      .with_automatic_caching_1h
      .with_strict_tools

    wire.default_max_tokens.should eq(1_024)
    wire.prompt_caching?.should be_true
    wire.automatic_caching?.should be_true
    wire.automatic_caching_ttl.should eq(Crig::Providers::Anthropic::CacheTtl::OneHour)
    wire.strict_tools?.should be_true

    # The caller's default replaces the dialect's.
    body = JSON.parse(String.new(messages_encode(wire, messages_request(max_tokens: nil)).body.bytes.not_nil!))
    body["max_tokens"].as_i.should eq(1_024)
  end

  it "gives the static prefix its own lifetime" do
    wire = messages_wire.with_static_prefix_cache_ttl(Crig::Providers::Anthropic::CacheTtl::OneHour)

    wire.static_prefix_cache_ttl.should eq(Crig::Providers::Anthropic::CacheTtl::OneHour)
    wire.prompt_caching?.should be_false

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("Reply with exactly: parity probe")],
      preamble: "System prompt",
      max_tokens: 32,
    )
    body = JSON.parse(String.new(messages_encode(wire, request).body.bytes.not_nil!))
    body["system"].as_a.last["cache_control"]["ttl"].as_s.should eq("1h")
    # The prefix alone: no provider-owned tail breakpoint.
    body["cache_control"]?.should be_nil
  end

  it "defaults automatic caching to the API's own TTL" do
    wire = messages_wire.with_automatic_caching

    wire.automatic_caching?.should be_true
    wire.automatic_caching_ttl.should be_nil
  end

  it "grants strict tools only where the dialect implements them" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("probe")],
      tools: [
        Crig::Completion::ToolDefinition.new(
          "lookup",
          "Look up a thing",
          JSON.parse(%({"type":"object","properties":{"query":{"type":"string","minLength":2}},"required":["query"]})),
        ),
      ],
      max_tokens: 32,
    )

    # Anthropic implements constrained tool schemas, so its wire sanitizes the
    # generated schema and marks the tool strict.
    strict_body = JSON.parse(
      String.new(messages_encode(messages_wire.with_strict_tools, request).body.bytes.not_nil!)
    )
    strict_body["tools"][0]["strict"].as_bool.should be_true
    strict_body["tools"][0]["input_schema"]["properties"]["query"]["minLength"]?.should be_nil
    strict_body["tools"][0]["input_schema"]["additionalProperties"].as_bool.should be_false

    # A gateway documents no constrained schemas, so asking for strict tools
    # leaves the generated schema exactly as rig built it.
    gateway = MessagesWire.new(
      MessagesConfig.with_dialect("gateway-key", MessagesDialects::ZAI),
      "glm-4",
    ).with_strict_tools
    gateway_body = JSON.parse(
      String.new(messages_encode(gateway, request).body.bytes.not_nil!)
    )
    gateway_body["tools"][0]["strict"]?.should be_nil
    gateway_body["tools"][0]["input_schema"]["properties"]["query"]["minLength"].as_i.should eq(2)
    gateway_body["tools"][0]["input_schema"].as_h.has_key?("additionalProperties").should be_false
  end

  it "sends no credential sentinel from a reloaded configuration" do
    key = "sk-live-do-not-leak"
    reloaded = MessagesConfig.from_json(MessagesConfig.new(key).to_json)
    encoded = messages_encode(MessagesWire.new(reloaded, "claude-haiku-4-5"))

    # The sentinel is not a credential: a reloaded wire carries an empty key,
    # never `[redacted]`.
    encoded.request.headers["x-api-key"].should eq("")
    encoded.request.headers["x-api-key"].should_not contain("redacted")
  end

  # upstream `the_same_turn_folds_identically_whether_it_was_buffered_or_streamed`
  it "folds the same turn identically whether it was buffered or streamed" do
    buffered = messages_fold(MESSAGES_UNARY_BODY)
    stream = messages_stream(MESSAGES_STREAMED_BODY)
    while stream.next_item
    end
    streamed = stream.finish

    streamed.choice.should eq(buffered.choice)
    streamed.usage.should eq(buffered.usage)
    streamed.model.should eq(buffered.model)
    streamed.finish_reason.should eq(buffered.finish_reason)
    streamed.message_id.should eq(buffered.message_id)

    streamed.choice.first.text.not_nil!.text.should eq("parity probe")
    streamed.usage.output_tokens.should eq(6)
    streamed.usage.input_tokens.should eq(14)
  end

  it "folds a streamed thinking block, sealing it with its signature" do
    body = <<-SSE
    event: message_start
    data: {"message":{"content":[],"id":"msg_think","model":"claude-sonnet-5-5","role":"assistant","stop_reason":null,"stop_sequence":null,"type":"message","usage":{"input_tokens":3,"output_tokens":1}},"type":"message_start"}

    event: content_block_start
    data: {"content_block":{"thinking":"","type":"thinking"},"index":0,"type":"content_block_start"}

    event: content_block_delta
    data: {"delta":{"thinking":"weighing it","type":"thinking_delta"},"index":0,"type":"content_block_delta"}

    event: content_block_delta
    data: {"delta":{"signature":"sig-1","type":"signature_delta"},"index":0,"type":"content_block_delta"}

    event: content_block_stop
    data: {"index":0,"type":"content_block_stop"}

    event: content_block_start
    data: {"content_block":{"text":"","type":"text"},"index":1,"type":"content_block_start"}

    event: content_block_delta
    data: {"delta":{"text":"an answer","type":"text_delta"},"index":1,"type":"content_block_delta"}

    event: content_block_stop
    data: {"index":1,"type":"content_block_stop"}

    event: message_delta
    data: {"delta":{"stop_reason":"end_turn","stop_sequence":null},"type":"message_delta","usage":{"output_tokens":4}}

    event: message_stop
    data: {"type":"message_stop"}

    SSE

    stream = messages_stream(body)
    while stream.next_item
    end
    finish = stream.finish

    reasoning = finish.choice.compact_map { |part| part.kind.reasoning? ? part.reasoning : nil }
    reasoning.size.should eq(1)
    reasoning[0].display_text.should eq("weighing it")
    reasoning[0].content.first.signature.should eq("sig-1")
    finish.choice.last.text.not_nil!.text.should eq("an answer")
    finish.usage.output_tokens.should eq(4)
  end

  it "folds a streamed tool call from its argument fragments" do
    body = <<-SSE
    event: message_start
    data: {"message":{"content":[],"id":"msg_call","model":"claude-haiku-4-5","role":"assistant","stop_reason":null,"stop_sequence":null,"type":"message","usage":{"input_tokens":2,"output_tokens":1}},"type":"message_start"}

    event: content_block_start
    data: {"content_block":{"id":"toolu_1","name":"add","input":{},"type":"tool_use"},"index":0,"type":"content_block_start"}

    event: content_block_delta
    data: {"delta":{"partial_json":"{\\"a\\":","type":"input_json_delta"},"index":0,"type":"content_block_delta"}

    event: content_block_delta
    data: {"delta":{"partial_json":"1}","type":"input_json_delta"},"index":0,"type":"content_block_delta"}

    event: content_block_stop
    data: {"index":0,"type":"content_block_stop"}

    event: message_delta
    data: {"delta":{"stop_reason":"tool_use","stop_sequence":null},"type":"message_delta","usage":{"output_tokens":5}}

    event: message_stop
    data: {"type":"message_stop"}

    SSE

    stream = messages_stream(body)
    while stream.next_item
    end
    finish = stream.finish

    calls = finish.choice.compact_map { |part| part.kind.tool_call? ? part.tool_call : nil }
    calls.size.should eq(1)
    calls[0].provider.try(&.call_id).should eq("toolu_1")
    calls[0].function.name.should eq("add")
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
    finish.finish_reason.try(&.kind.tool_calls?).should be_true
  end

  it "mints a distinct id for each id-less tool call a stream carries" do
    body = "event: message_start\n" +
           %(data: {"message":{"content":[],"id":"msg_1","model":"claude-haiku-4-5","role":"assistant","stop_reason":null,"type":"message","usage":{"input_tokens":1,"output_tokens":1}},"type":"message_start"}) +
           "\n\n" +
           [0, 1].flat_map do |index|
             [
               "event: content_block_start\n",
               %(data: {"content_block":{"id":"","input":{},"name":"add","type":"tool_use"},"index":#{index},"type":"content_block_start"}),
               "\n\nevent: content_block_delta\n",
               %(data: {"delta":{"partial_json":"{}","type":"input_json_delta"},"index":#{index},"type":"content_block_delta"}),
               "\n\nevent: content_block_stop\n",
               %(data: {"index":#{index},"type":"content_block_stop"}),
               "\n\n",
             ]
           end.join +
           "event: message_delta\n" +
           %(data: {"delta":{"stop_reason":"tool_use","stop_sequence":null},"type":"message_delta","usage":{"output_tokens":2}}) +
           "\n\nevent: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"

    final = messages_stream(body).finish
    calls = final.choice.compact_map { |part| part.kind.tool_call? ? part.tool_call : nil }

    calls.size.should eq(2)
    # An empty provider id is not an id: rig issues one per call, so two
    # id-less calls never collapse onto the empty string.
    calls.each { |call| call.provider.should be_nil }
    calls[0].id.should_not eq(calls[1].id)
  end

  it "fails a stream that carries the provider's error envelope" do
    body = <<-SSE
    event: message_start
    data: {"message":{"content":[],"id":"msg_err","model":"claude-haiku-4-5","role":"assistant","stop_reason":null,"stop_sequence":null,"type":"message","usage":{"input_tokens":2,"output_tokens":1}},"type":"message_start"}

    event: error
    data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}

    SSE

    stream = messages_stream(body)
    error = expect_raises(Crig::ProviderError) do
      while stream.next_item
      end
    end
    error.message.to_s.should contain("Overloaded")
  end

  it "fails a stream that stops without the provider's end" do
    body = <<-SSE
    event: message_start
    data: {"message":{"content":[],"id":"msg_cut","model":"claude-haiku-4-5","role":"assistant","stop_reason":null,"stop_sequence":null,"type":"message","usage":{"input_tokens":2,"output_tokens":1}},"type":"message_start"}

    event: content_block_start
    data: {"content_block":{"text":"","type":"text"},"index":0,"type":"content_block_start"}

    event: content_block_delta
    data: {"delta":{"text":"cut","type":"text_delta"},"index":0,"type":"content_block_delta"}

    SSE

    stream = messages_stream(body)
    expect_raises(Crig::ProviderError) do
      while stream.next_item
      end
    end
  end
end
