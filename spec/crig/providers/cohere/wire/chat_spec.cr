require "../../../../spec_helper"

# Cohere's chat wire (upstream `providers/cohere/wire.rs::Chat`, #2538, #2548):
# `POST /v2/chat` with the provider's bearer credential, one typed body for both
# modes, and a decoder that folds the reply into the turn. Driven from the
# recorded bytes upstream records, with no socket.
#
# Divergence, registered in `plans/v43.md`: the ported wire encodes the unary
# mode only and refuses a streamed request at encode time until
# `ChatDecoder`'s SSE half (`providers/cohere/streaming.rs`) is ported, so no
# request leaves that the decoder cannot fold.
private alias ChatWire = Crig::Providers::Cohere::Wire::Chat
private alias ChatConfig = Crig::Providers::Cohere::CohereConfig

# `crates/rig-cassette/fixtures/cassettes/cohere/agent/
# max_tokens_sets_max_tokens_finish_reason.yaml`'s request, verbatim.
COHERE_RECORDED_REQUEST = %({"documents":[],"max_tokens":4,"messages":[{"content":[{"text":"Write a detailed fifty-word description of the ocean.","type":"text"}],"role":"user"}],"model":"command-a-03-2025"})

# That cassette's reply, byte for byte.
COHERE_UNARY_BODY = %({"finish_reason":"MAX_TOKENS","id":"20ae3cc4-46d2-4e78-8566-83649fbfc218","message":{"content":[{"text":"The ocean,","type":"text"}],"role":"assistant"},"usage":{"billed_units":{"input_tokens":11,"output_tokens":3},"cached_tokens":448,"tokens":{"input_tokens":506,"output_tokens":4}}})

private def cohere_chat_wire(
  config : ChatConfig = ChatConfig.new("cohere-test-key"),
  model : String = "command-a-03-2025",
) : ChatWire
  config.completion(model)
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

describe Crig::Providers::Cohere::Wire::Chat do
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
    encoded.request_id_header.should be_nil
    cohere_chat_wire.describe.name.should eq("cohere")
    cohere_chat_wire.describe.model.should eq("command-a-03-2025")
  end

  it "builds the body the recording carries" do
    encoded = cohere_chat_wire.encode(cohere_recorded_request, Crig::Wire::Mode::Unary)

    JSON.parse(String.new(encoded.body.bytes.not_nil!)).should eq(JSON.parse(COHERE_RECORDED_REQUEST))
  end

  it "refuses a streamed request until the SSE decoder lands" do
    error = expect_raises(Crig::EncodeError) do
      cohere_chat_wire.encode(cohere_recorded_request, Crig::Wire::Mode::Streaming)
    end
    error.message.to_s.should contain("stream")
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
end
