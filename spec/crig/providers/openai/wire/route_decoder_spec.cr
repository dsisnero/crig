require "../../../../spec_helper"

# The route-dispatching decoder (upstream `wire::route::OpenAiDecoder`,
# #2538): the adapter that narrows a classified union event to the route's own
# state machine.
#
# Upstream's `OpenAiEvent` is the decoder's event and the writer is the
# operation's, so its match arms are two lines. The port's `decode` takes the
# event the decoder classifies, so the union decoder has to hold one
# sub-decoder and answer the other route's events without writing — which is
# what upstream does too, because the driver feeds each decoder only its own
# classifier's events.
private alias RouteWire = Crig::Providers::OpenAI::Wire::OpenAiWire
private alias RouteConfig = Crig::Providers::OpenAI::OpenAIConfig
private alias RouteKind = Crig::Providers::OpenAI::Wire::Route
private alias RouteEvent = Crig::Providers::OpenAI::Wire::OpenAiEvent
private alias RouteWriter = Crig::Providers::OpenAI::Wire::Writer
private alias RouteRequest = Crig::Completion::Request::CompletionRequest

# One reply's writer, for a decode the driver has not opened.
private def route_shared : Crig::Wire::Shared(
  Crig::Operation::Completion,
  Crig::Streaming::StreamEvent,
  Crig::Operation::Finish,
  Crig::Operation::Turn,
)
  Crig::Wire::Shared(
    Crig::Operation::Completion,
    Crig::Streaming::StreamEvent,
    Crig::Operation::Finish,
    Crig::Operation::Turn,
  ).new(Crig::Operation::Turn.new("openai"))
end

private def route_writer(shared) : RouteWriter
  RouteWriter.new(shared)
end

private def route_chat_wire : RouteWire
  RouteConfig.new("test-key").with_route(RouteKind::Chat).completion("gpt-4o")
end

private def route_responses_wire : RouteWire
  RouteConfig.new("test-key").with_route(RouteKind::Responses).completion("gpt-5.2")
end

private def route_prompt : RouteRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("say hi")],
  )
end

describe Crig::Providers::OpenAI::Wire::OpenAiDecoder do
  it "classifies a chat frame into the chat arm of the union event" do
    decoder = route_chat_wire.decoder
    classified = decoder.classify(Crig::HttpClient::WireFrame.text(chat_text("pong")))
    classified.kind.known?.should be_true
    event = classified.known.not_nil!
    event.kind.should eq(RouteEvent::Kind::Chat)
    event.chat_event.not_nil!.kind.chunk?.should be_true
    event.responses_event.should be_nil
  end

  it "classifies a Responses frame into the responses arm of the union event" do
    decoder = route_responses_wire.decoder
    classified = decoder.classify(Crig::HttpClient::WireFrame.text("[DONE]"))
    classified.kind.known?.should be_true
    event = classified.known.not_nil!
    event.kind.should eq(RouteEvent::Kind::Responses)
    event.responses_event.not_nil!.kind.sentinel?.should be_true
    event.chat_event.should be_nil
  end

  it "narrows a chat event to the chat sub-decoder's writer" do
    decoder = route_chat_wire.decoder
    shared = route_shared
    event = decoder.classify(Crig::HttpClient::WireFrame.text(chat_text("pong"))).known.not_nil!
    decoder.decode(event, route_writer(shared)).more?.should be_true
    # The chat state machine wrote the text part the chunk carried.
    shared.items.empty?.should be_false
  end

  it "does not write another route's event" do
    # Each decoder is built for one route; the driver only ever hands it its
    # own classifier's events. A cross-route event is not this route's to
    # write, so it reports `More` and nothing appears in the reply.
    chat_shared = route_shared
    route_chat_wire.decoder.decode(
      RouteEvent.responses(Crig::Providers::OpenAI::ResponsesEvent.sentinel),
      route_writer(chat_shared),
    ).more?.should be_true
    chat_shared.items.empty?.should be_true

    responses_shared = route_shared
    route_responses_wire.decoder.decode(
      RouteEvent.chat(Crig::Providers::OpenAI::Wire::Chat::ChatEvent.done),
      route_writer(responses_shared),
    ).more?.should be_true
    responses_shared.items.empty?.should be_true
  end

  it "ends a chat stream at EOF through the route's own decoder" do
    # A dialect that never sends `[DONE]`: the chat decoder's `eof` finishes
    # from the finish reason it saw. If the union decoder did not delegate,
    # the base class would report a truncated reply.
    transport = WireSpecStreamTransport.new(stream_frames(chat_text("pong"), chat_finish("stop")))
    response = Crig::Driver::Model.new(route_chat_wire, transport).stream(route_prompt).finish
    response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join.should eq("pong")
  end

  it "folds a responses unary reply through the union decoder" do
    events = [
      ResponsesFoldFixtures.completed(0, [
        ResponsesFoldFixtures.message_item("msg_1", "pong"),
      ], ResponsesFoldFixtures.usage(1, 1)),
    ]
    client = HttpTransportSpecClient.new(body: ResponsesFoldFixtures.terminal_body(events).to_slice)
    response = Crig::Driver::Model.new(route_responses_wire, Crig::Driver::HttpTransport.new(client))
      .call(route_prompt)
    response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join.should eq("pong")
  end
end
