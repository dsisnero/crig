require "../../../../spec_helper"
require "../../../../support/messages_native_history"
private alias MTE = MessagesNativeHistory

describe "Messages terminal and field validation" do
  it "requires the provider stop reason even when message_stop arrives" do
    frames = MTE.reply([MTE.block(0, JSON.parse(%({"type":"text","text":"partial"})))])
    frames.last["delta"].as_h["stop_reason"] = JSON::Any.new(nil)
    frames << JSON.parse(%({"type":"message_stop"}))
    expect_raises(Crig::ProviderError) { MTE.decode(frames) }
  end

  it "keeps a leading fallback without replay and refuses one after output" do
    fallback = JSON.parse(%({"type":"fallback","model":"claude-opus-4-8"}))
    text = JSON.parse(%({"type":"text","text":"hi"}))
    response = MTE.decode(MTE.reply([MTE.block(0, fallback), MTE.block(1, text)]))
    response.choice[0].opaque.try(&.replay?).should be_false
    MTE.sent(response)["messages"][1]["content"].should eq(JSON::Any.new([text]))
    expect_raises(Crig::ProviderError, /mid-output model fallback/) { MTE.decode(MTE.reply([MTE.block(0, text), MTE.block(1, fallback)])) }
  end

  it "classifies raw known events and null message_start without premature validation" do
    decoder = MTE.wire.decoder
    MTE::A::Wire::MessagesDecoder::KNOWN_EVENT_TYPES.each do |kind|
      frame = Crig::HttpClient::WireFrame.text({"type" => kind}.to_json)
      decoder.classify(frame).kind.known?.should be_true
    end
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"type":"invented"}))).kind.unknown?.should be_true
    decoder.classify(Crig::HttpClient::WireFrame.text("{not json")).kind.corrupt?.should be_true
    expect_raises(Crig::ProviderError) { MTE.decode([JSON.parse(%({"type":"message_start","message":null}))]) }
  end

  it "counts cache input once and reads terminal numeric strings with explicit zero cache counts" do
    start = JSON.parse(%({"type":"message_start","message":{"id":"msg_1","model":"reported","usage":{"input_tokens":"10","output_tokens":0,"cache_creation_input_tokens":"4","cache_read_input_tokens":"6"}}}))
    terminal = JSON.parse(%({"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":"3"}}))
    response = MTE.decode([start, terminal])
    response.usage.input_tokens.should eq(20)
    response.usage.output_tokens.should eq(3)
    response.usage.total_tokens.should eq(23)
    response.usage.cached_input_tokens.should eq(6)
    response.usage.cache_creation_input_tokens.should eq(4)
    terminal.as_h["usage"] = JSON.parse(%({"input_tokens":0,"output_tokens":3,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}))
    response = MTE.decode([start, terminal])
    response.usage.input_tokens.should eq(10)
    response.usage.cached_input_tokens.should eq(0)
    start["message"]["usage"].as_h["input_tokens"] = JSON::Any.new(3_000_000_000_i64)
    MTE.decode([start, terminal]).usage.input_tokens.should eq(3_000_000_000_i64)
  end

  it "folds an empty whole reply the same as a stream for every terminal reason" do
    %w[end_turn tool_use max_tokens refusal].each do |reason|
      unary = MTE.decode([MTE.whole([] of JSON::Any, reason)], false)
      stream = MTE.decode(MTE.reply([] of Array(JSON::Any), reason))
      stream.message.should eq(unary.message)
      stream.choice.should be_empty
    end
  end

  it "preserves refusal explanations and the raw error envelope" do
    ["cannot comply", "  ", ""].each do |explanation|
      body = MTE.whole([] of JSON::Any, "refusal", JSON.parse({"stop_details" => {"explanation" => explanation}}.to_json))
      response = MTE.decode([body], false)
      response.stop.failure?.should be_true
      response.stop.reason.should eq(explanation.empty? ? "The model refused to complete the request" : explanation)
    end
    %w[stop length tool_calls content_filter model_length provider_future].each do |unknown|
      response = MTE.decode([MTE.whole([] of JSON::Any, unknown)], false)
      response.finish_reason.try(&.kind.other?).should be_true
      response.stop.failure?.should be_true
    end
    raw = %({"type":"error","error":{"type":"overloaded_error","message":"busy"},"extra":true})
    error = expect_raises(Crig::ProviderError) { MTE.decode([JSON.parse(raw)]) }
    error.to_s.should contain("busy")
    MTE.wire.decoder.classify(Crig::HttpClient::WireFrame.text(raw)).known.try(&.raw).should eq(raw)
  end
end

# Pinned `providers/anthropic/streaming.rs::Counts` and
# `extension.rs::CacheCreation` read `u64`. A counter past the signed range is a
# number `JSON::Any` cannot hold, so the frames are fed as their raw bytes; the
# usage keeps each count exact and saturates the input's cache split.
describe "Messages full-width counters" do
  it "keeps a full-width count exact and saturates the cache split" do
    maximal = UInt64::MAX
    raw = Crig::JSONUtils.parse_full_width(
      %({"input_tokens":#{maximal - 2},"output_tokens":4,"cache_read_input_tokens":3,"cache_creation_input_tokens":2})
    )
    usage = Crig::Providers::Anthropic::Wire::MessagesCounts.new(raw).usage
    # The split is added into the input, which saturates at the unsigned maximum.
    usage.input_tokens.should eq(maximal)
    usage.output_tokens.should eq(4)
    usage.total_tokens.should eq(maximal)
    usage.cached_input_tokens.should eq(3)
    usage.cache_creation_input_tokens.should eq(2)
  end

  it "reads full-width counters through the wire in both modes" do
    maximal = UInt64::MAX
    start = %({"type":"message_start","message":{"id":"msg_1","model":"reported","usage":{"input_tokens":#{maximal - 1},"output_tokens":0,"cache_creation_input_tokens":2,"cache_read_input_tokens":3}}})
    terminal = %({"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":4}})
    [false, true].each do |streamed|
      transport = WireSpecStreamTransport.new([start, terminal].map { |body| Crig::HttpClient::WireFrame.text(body) })
      driver = Crig::Driver::Model.new(MTE.wire, transport)
      request = Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hello")], max_tokens: 32)
      response = streamed ? driver.stream(request).finish : driver.call(request)
      response.usage.input_tokens.should eq(maximal)
      response.usage.output_tokens.should eq(4)
      response.usage.cached_input_tokens.should eq(3)
      response.usage.cache_creation_input_tokens.should eq(2)
    end
  end
end
