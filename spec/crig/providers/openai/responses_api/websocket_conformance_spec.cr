require "../../../../spec_helper"

# Upstream `tests/streaming_conformance_websocket.rs`: the
# `openai_responses_websocket` family's conformance manifest
# (`partial_tool_args`, `zero_usage_terminal`, `malformed_frame`,
# `unknown_event_frame`, `refusal`) over a real stream shape.
#
# The frames are the HTTP family's fixtures re-wrapped as one websocket message
# per SSE `data:` line — the wire events are identical across the two
# transports, only the framing differs. Each scenario drives the production
# session loop over a scripted peer, then folds the same frames through the
# Responses wire, which is the stream a consumer observes.
private alias WsConformanceSession = Crig::Providers::OpenAI::ResponsesWebSocketSession
private alias WsConformanceEvent = Crig::Providers::OpenAI::ResponsesWebSocketEvent

private def ws_conformance_model : Crig::Providers::OpenAI::ResponsesCompletionModel
  Crig::Providers::OpenAI::ResponsesCompletionModel.new(
    Crig::Providers::OpenAI::Client.new("test-key"),
    "gpt-5.4",
  )
end

private def ws_conformance_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hello")],
  )
end

# One scripted turn through the production session loop: every event the
# session read, and the session error that ended it when one did.
private def ws_conformance_drain(frames : Array(JSON::Any))
  script = WebSocketScript::Script.turn(frames.map(&.to_json))
  session = WsConformanceSession.from_connection(ws_conformance_model, script.connection)
  session.send(ws_conformance_request)

  events = [] of WsConformanceEvent
  failure = nil.as(Exception?)
  loop do
    begin
      event = session.next_event
    rescue error : Exception
      failure = error
      break
    end
    events << event
    break if event.terminal?
  end
  session.close
  {events: events, failure: failure}
end

private def ws_conformance_terminal(usage : JSON::Any?) : JSON::Any
  JSON.parse({
    "type"            => "response.completed",
    "sequence_number" => 99,
    "response"        => {
      "id"         => "resp_1",
      "object"     => "response",
      "created_at" => 0,
      "status"     => "completed",
      "model"      => "gpt-5.4",
      "output"     => [] of JSON::Any,
      "tools"      => [] of JSON::Any,
      "usage"      => usage,
    },
  }.to_json)
end

private def ws_conformance_usage : JSON::Any
  JSON.parse({
    "input_tokens"          => 10,
    "output_tokens"         => 5,
    "output_tokens_details" => {"reasoning_tokens" => 0},
    "total_tokens"          => 15,
  }.to_json)
end

private def ws_conformance_text_delta(text : String) : JSON::Any
  JSON.parse({
    "type"            => "response.output_text.delta",
    "content_index"   => 0,
    "delta"           => text,
    "item_id"         => "msg_1",
    "output_index"    => 0,
    "sequence_number" => 1,
  }.to_json)
end

private def ws_conformance_partial_call : Array(JSON::Any)
  [
    JSON.parse({
      "type"            => "response.output_item.added",
      "output_index"    => 0,
      "sequence_number" => 1,
      "item"            => {
        "type"      => "function_call",
        "id"        => "fc_1",
        "arguments" => "",
        "call_id"   => "call_1",
        "name"      => "get_weather",
        "status"    => "in_progress",
      },
    }.to_json),
    JSON.parse({
      "type"            => "response.function_call_arguments.delta",
      "item_id"         => "fc_1",
      "output_index"    => 0,
      "sequence_number" => 2,
      "delta"           => %({"cit),
    }.to_json),
  ]
end

describe "OpenAI Responses websocket streaming conformance" do
  it "never synthesizes a terminal record for a reply cut mid-tool-arguments" do
    frames = ws_conformance_partial_call
    drained = ws_conformance_drain(frames)
    drained[:failure].should_not be_nil

    # The same frames through the wire: the reply is cut before the provider
    # ended it, so no terminal record exists and a call that never closed never
    # surfaces.
    wire = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key")
      .responses("gpt-5.4")
    wire_frames = frames.map { |frame| Crig::HttpClient::WireFrame.text(frame.to_json) }
    stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(wire_frames))
      .stream(ws_conformance_request)
    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    begin
      stream.each_item { |item| items << item }
      fail "a reply cut mid-call must not end"
    rescue Crig::ProviderError
    end

    delivered = Crig::Streaming.delivered(items)
    delivered.any?(&.tool_call).should be_false
    # A reply the provider did not end is a failed turn, whatever it holds.
    stream.partial.error.should_not be_nil
  end

  it "preserves terminal usage and reports none when the terminal omits it" do
    frames = [ws_conformance_text_delta("hi"), ws_conformance_terminal(ws_conformance_usage)]
    drained = ws_conformance_drain(frames)
    drained[:failure].should be_nil
    drained[:events].first.item.try(&.["item_id"]?).try(&.as_s?).should eq("msg_1")

    _, reported = responses_wire_items(frames)
    reported.usage.total_tokens.should eq(15)

    absent = [ws_conformance_text_delta("hi"), ws_conformance_terminal(nil)]
    drained = ws_conformance_drain(absent)
    drained[:failure].should be_nil
    _, response = responses_wire_items(absent)
    response.usage.is_reported?.should be_false
  end

  it "ends the reply on a malformed frame, keeping the content before it" do
    # A websocket message that is not JSON at all fails the session.
    script = WebSocketScript::Script.turn([
      ws_conformance_text_delta("hi").to_json,
      "{not json",
    ])
    session = WsConformanceSession.from_connection(ws_conformance_model, script.connection)
    session.send(ws_conformance_request)
    session.next_event.item.try(&.["item_id"]?).try(&.as_s?).should eq("msg_1")
    error = expect_raises(Crig::ProviderError) { session.next_event }
    error.kind.json?.should be_true
    # The failed turn ends the session: no later read succeeds on it.
    expect_raises(Crig::ProviderError) { session.next_event }
    session.close

    # The same frame through the wire is one corrupt frame that ends the
    # reply: the text before it was delivered, and there is no response.
    wire = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key")
      .responses("gpt-5.4")
    wire_frames = [
      Crig::HttpClient::WireFrame.text(ws_conformance_text_delta("hi").to_json),
      Crig::HttpClient::WireFrame.text("{not json"),
    ]
    stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(wire_frames))
      .stream(ws_conformance_request)
    kept = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    begin
      stream.each_item { |item| kept << item }
      fail "a malformed frame must end the reply"
    rescue Crig::ProviderError
    end
    Crig::Streaming.delivered(kept).flat_map(&.text.try(&.text).to_s).join.should eq("hi")
    stream.partial.error.should_not be_nil
  end

  it "skips an unknown event type without an error" do
    unknown = JSON.parse({
      "type"            => "response.web_search_call.searching",
      "output_index"    => 0,
      "sequence_number" => 4,
      "item_id"         => "ws_1",
    }.to_json)
    frames = [ws_conformance_text_delta("hi"), unknown, ws_conformance_terminal(ws_conformance_usage)]

    drained = ws_conformance_drain(frames)
    drained[:failure].should be_nil
    drained[:events].last.terminal?.should be_true

    # The wire keeps the frame out of the answer but passes it to the consumer
    # as one unknown item.
    items, response = responses_wire_items(frames)
    items.count(&.kind.unknown?).should eq(1)
    response.choice.size.should eq(1)

    control_items, control = responses_wire_items([
      ws_conformance_text_delta("hi"),
      ws_conformance_terminal(ws_conformance_usage),
    ])
    response.choice.should eq(control.choice)
  end

  it "delivers refusal text without an error" do
    refusal = JSON.parse({
      "type"            => "response.refusal.delta",
      "content_index"   => 0,
      "delta"           => "I cannot help with that.",
      "item_id"         => "msg_1",
      "output_index"    => 0,
      "sequence_number" => 1,
    }.to_json)
    frames = [refusal, ws_conformance_terminal(ws_conformance_usage)]

    drained = ws_conformance_drain(frames)
    drained[:failure].should be_nil

    _, response = responses_wire_items(frames)
    response.error.should be_nil
    response.choice.compact_map { |part| part.text.try(&.text) }.join.should eq("I cannot help with that.")
  end
end

# Ported from `responses_api/websocket/tests.rs`
# (`a_turn_records_the_response_its_events_rebuild`): a socket turn's `raw` is
# the response object its events add up to — the terminal document with the
# items the item events stated, in output order.
describe "OpenAI Responses websocket turn document" do
  it "records the response the turn's events rebuild" do
    item = JSON.parse(<<-JSON)
      {"type": "message", "id": "msg_1", "role": "assistant", "status": "completed",
       "content": [{"type": "output_text", "text": "pong", "annotations": []}]}
      JSON
    response = ->(status : String) do
      JSON.parse({
        "id"         => "resp_123",
        "object"     => "response",
        "created_at" => 0,
        "status"     => status,
        "model"      => "gpt-5.4",
        "usage"      => {
          "input_tokens"          => 1,
          "output_tokens"         => 2,
          "output_tokens_details" => {"reasoning_tokens" => 0},
          "total_tokens"          => 3,
        },
        "output" => [] of JSON::Any,
        "tools"  => [] of JSON::Any,
      }.to_json)
    end

    folded = responses_wire_fold([
      JSON.parse({"type" => "response.created", "response" => response.call("in_progress")}.to_json),
      JSON.parse({"type" => "response.output_item.added", "output_index" => 0,
                  "item" => {"type" => "message", "id" => "msg_1", "role" => "assistant", "content" => [] of JSON::Any}}.to_json),
      JSON.parse({"type" => "response.output_text.delta", "output_index" => 0, "content_index" => 0,
                  "item_id" => "msg_1", "delta" => "pong"}.to_json),
      JSON.parse({"type" => "response.output_item.done", "output_index" => 0, "item" => item}.to_json),
      JSON.parse({"type" => "response.completed", "response" => response.call("completed")}.to_json),
    ])

    expected = response.call("completed").as_h
    expected["output"] = JSON::Any.new([item])
    folded.raw.should eq(JSON::Any.new(expected))
  end
end
