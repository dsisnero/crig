require "../../spec_helper"

# The first ported cells of `providers/openai/wire/chat/tests.rs` (upstream
# #2538, #2617) driven from the committed provider cassettes instead of
# hand-written bodies: each turn under `raw_capture_matrix` and
# `raw_stream_capture_matrix` is the same prompt answered both ways, so a
# unary fold and a streamed fold agreeing is the wire's synthesis working, not
# two hand-written fixtures the port made agree by accident.
private def recorded_chat_wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
    .chat("gpt-4.1-nano")
end

private def recorded_chat_model(recording : Crig::Cassette::Recording) : Crig::Driver::Model
  Crig::Driver::Model.new(
    recorded_chat_wire,
    Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
  )
end

private def recorded_prompt(
  text : String = "Reply with exactly the single word: pong",
  max_tokens : Int64 = 16,
) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(text)],
    temperature: 0.0,
    max_tokens: max_tokens,
  )
end

# The recorded turn's request: one tool, forced, as the capture named it.
private def recorded_ping_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("Call ping exactly once with no arguments.")],
    tools: [
      Crig::Completion::ToolDefinition.new(
        "ping",
        "Matrix tool ping",
        JSON.parse(%({"type":"object","properties":{},"additionalProperties":false})),
      ),
    ],
    temperature: 0.0,
    max_tokens: 64,
    tool_choice: Crig::Completion::ToolChoice.required,
  )
end

# Fold both recorded shapes of one turn, each from its own cassette, and hand
# back the two responses. Both recordings must be read whole.
private def fold_recorded_turn(
  unary_cassette : String,
  stream_cassette : String,
  request : Crig::Completion::Request::CompletionRequest,
)
  buffered = Crig::Cassette.replay(unary_cassette) do |_client, recording|
    response = recorded_chat_model(recording).call(request)
    recording.verify!
    response
  end

  streamed = Crig::Cassette.replay(stream_cassette) do |_client, recording|
    stream = recorded_chat_model(recording).stream(request)
    while stream.next_item
    end
    response = stream.finish
    recording.verify!
    response
  end

  {buffered, streamed}
end

# The recorded reply of a cassette, for a cell that asserts against the bytes
# rather than against a hand-written copy of them.
private def recorded_reply_body(cassette : String) : String
  Crig::Cassette.load(cassette).interactions.first.response.body
end

private def recorded_request_body(cassette : String) : String
  Crig::Cassette.load(cassette).interactions.first.request.body || ""
end

describe "Crig::Cassette recorded OpenAI Chat turns" do
  it "folds a recorded text turn alike from both reply shapes" do
    buffered, streamed = fold_recorded_turn(
      "openai/raw_capture_matrix/chat_raw_round_trips_typed",
      "openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed",
      recorded_prompt,
    )

    buffered.choice.should eq(streamed.choice)
    buffered.usage.should eq(streamed.usage)
    buffered.finish_reason.should eq(streamed.finish_reason)
    buffered.model.should eq(streamed.model)

    # The fixture, so a change in the recorded bytes cannot make the
    # agreement vacuous.
    buffered.choice.map { |part| part.text.try(&.text) }.compact.should eq(["pong"])
    buffered.usage.input_tokens.should eq(15)
    buffered.usage.output_tokens.should eq(1)
    buffered.usage.total_tokens.should eq(16)
    buffered.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
    buffered.model.should eq("gpt-4.1-nano-2025-04-14")
  end

  it "folds a recorded tool-call turn alike from both reply shapes" do
    buffered, streamed = fold_recorded_turn(
      "openai/raw_capture_matrix/chat_tool_call_raw_round_trips_typed",
      "openai/raw_stream_capture_matrix/chat_tool_call_stream_raw_round_trips_typed",
      recorded_ping_prompt,
    )

    buffered.usage.should eq(streamed.usage)
    buffered.finish_reason.should eq(streamed.finish_reason)

    # The unary body delivers the call whole and the stream delivers it in
    # fragments, so equality here is the synthesis working rather than two
    # copies of one mapping agreeing. Each recording mints its own call id, so
    # the ids are checked against their own bytes instead.
    buffered_calls = buffered.choice.compact_map(&.tool_call)
    streamed_calls = streamed.choice.compact_map(&.tool_call)
    buffered_calls.size.should eq(1)
    streamed_calls.size.should eq(1)
    call = buffered_calls.first
    streamed_call = streamed_calls.first

    call.function.should eq(streamed_call.function)
    call.signature.should eq(streamed_call.signature)
    call.provider.try(&.item_id).should eq(streamed_call.provider.try(&.item_id))
    call.additional_params.should eq(streamed_call.additional_params)

    {
      {call, "openai/raw_capture_matrix/chat_tool_call_raw_round_trips_typed"},
      {streamed_call, "openai/raw_stream_capture_matrix/chat_tool_call_stream_raw_round_trips_typed"},
    }.each do |recorded_call, cassette|
      call_id = recorded_call.provider.try(&.call_id) || fail("the call keeps the provider's id")
      recorded_reply_body(cassette).should contain(%("id":"#{call_id}"))
      recorded_call.wire_call_id.should eq(call_id)
    end

    call.function.name.should eq("ping")
    call.function.arguments.should eq(JSON.parse("{}"))
    buffered.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls))
    buffered.usage.output_tokens.should eq(10)
  end

  it "encodes the recorded text turn's request for either mode" do
    # The cassette pins the bytes the provider saw, so the encoder is checked
    # against the request the capture actually sent rather than against a
    # hand-written copy of it.
    unary = recorded_chat_wire.encode(recorded_prompt, Crig::Wire::Mode::Unary)
    streaming = recorded_chat_wire.encode(recorded_prompt, Crig::Wire::Mode::Streaming)

    JSON.parse(String.new(unary.body.bytes || raise "a chat body is bytes")).should eq(
      JSON.parse(recorded_request_body("openai/raw_capture_matrix/chat_raw_round_trips_typed"))
    )
    JSON.parse(String.new(streaming.body.bytes || raise "a chat body is bytes")).should eq(
      JSON.parse(recorded_request_body("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed"))
    )

    # The tool-call turn's request too, so the record keeps covering how tools
    # and a forced choice are spelled.
    JSON.parse(String.new(recorded_chat_wire.encode(recorded_ping_prompt, Crig::Wire::Mode::Unary).body.bytes || raise "bytes")).should eq(
      JSON.parse(recorded_request_body("openai/raw_capture_matrix/chat_tool_call_raw_round_trips_typed"))
    )
    JSON.parse(String.new(recorded_chat_wire.encode(recorded_ping_prompt, Crig::Wire::Mode::Streaming).body.bytes || raise "bytes")).should eq(
      JSON.parse(recorded_request_body("openai/raw_stream_capture_matrix/chat_tool_call_stream_raw_round_trips_typed"))
    )
  end

  it "reads the recorded streamed reply back as the unary body" do
    folded = Crig::Cassette.replay("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed") do |_client, recording|
      stream = recorded_chat_model(recording).stream(recorded_prompt)
      while stream.next_item
      end
      response = stream.finish
      recording.verify!
      response
    end

    document = folded.raw_response
    # The `chat.completion` body a unary reply of the same turn states.
    document["object"].as_s.should eq("chat.completion")
    document["usage"]["prompt_tokens"].as_i.should eq(15)
    document["usage"]["completion_tokens"].as_i.should eq(1)
    document["usage"]["total_tokens"].as_i.should eq(16)
    document["choices"][0]["finish_reason"].as_s.should eq("stop")
    document["id"].as_s.should eq("chatcmpl-ERDEjqR7jZwof3Z8rp9fSZLyzQ0qw")
    document["model"].as_s.should eq("gpt-4.1-nano-2025-04-14")

    # The provider-native fields the wire does not normalize reach the caller
    # here, at the top level the unary body states them at.
    document["service_tier"].as_s.should eq("default")
    document["system_fingerprint"].as_s.should eq("fp_0b80e335b8")

    # And the normalized view agrees with it.
    folded.usage.input_tokens.should eq(15)
    folded.usage.output_tokens.should eq(1)
    folded.usage.total_tokens.should eq(16)
    folded.model.should eq("gpt-4.1-nano-2025-04-14")
  end

  it "keeps every recorded envelope field, object included" do
    folded = Crig::Cassette.replay("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed") do |_client, recording|
      stream = recorded_chat_model(recording).stream(recorded_prompt)
      while stream.next_item
      end
      response = stream.finish
      recording.verify!
      response
    end

    # `object` is on every chunk of the fixture and must survive as the unary
    # tag: a named field would have consumed the key and dropped it while its
    # neighbours kept.
    document = folded.raw_response
    document["object"].as_s.should eq("chat.completion")
    document["service_tier"].as_s.should eq("default")
    document["system_fingerprint"].as_s.should eq("fp_0b80e335b8")
  end
end
