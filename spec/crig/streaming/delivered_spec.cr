require "../../spec_helper"

# Upstream `streaming::delivered` and `streaming/tests.rs`: the content a
# stream's items delivered, and the failed partial a reply cut short leaves.
private alias HStream = Crig::Streaming::StreamEvent
private alias HItem = Crig::Streaming::Item(HStream)

private def delivered_item(event : HStream) : HItem
  HItem.event(event)
end

private def delivered_unknown : HItem
  HItem.unknown(Crig::Streaming::UnknownPayload.new(JSON.parse(%({"type":"web_search_call"}))))
end

describe "Crig::Streaming.delivered" do
  it "reads the parts a sequence delivered, including the text still open" do
    items = [
      delivered_item(HStream.start(Crig::Streaming::Part.of(0), Crig::Streaming::PartKind::Reasoning)),
      delivered_item(HStream.reasoning(Crig::Streaming::Part.of(0), "weigh")),
      delivered_item(HStream.ended(
        Crig::Streaming::Part.of(0),
        Crig::Completion::AssistantContent.reasoning("weigh"))),
      delivered_item(HStream.start(Crig::Streaming::Part.of(1), Crig::Streaming::PartKind::Text)),
      delivered_item(HStream.text(Crig::Streaming::Part.of(1), "half an ")),
      delivered_unknown,
      delivered_item(HStream.text(Crig::Streaming::Part.of(1), "answer")),
    ]

    content = Crig::Streaming.delivered(items)

    content.map(&.kind).should eq([
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::Text,
    ])
    content[0].reasoning.try(&.text).should eq("weigh")
    # The open text part reports what it took so far.
    content[1].text.try(&.text).should eq("half an answer")
    # No provider end arrived, so nothing replays an item.
    content.each { |part| part.native.should be_nil }
  end

  it "reads nothing from an empty sequence" do
    Crig::Streaming.delivered([] of HItem).should be_empty
  end
end

describe "a partial turn after an error" do
  it "is marked failed, whatever it holds" do
    # The upstream cell's scripted wire states no finish reason (its scripted
    # target says so), so the failure is what the partial reports.
    wire = CompletionSpecWire.new
    frames = stream_frames("start", "answer", "boom")
    stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
      .stream(Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("hi")]))

    raised = expect_raises(WireSpecStreamFailure) do
      while stream.next_item
      end
    end
    raised.message.should eq("provider down")

    turn = stream.partial.message.not_nil!.assistant_turn.not_nil!
    stop = turn.stop.not_nil!
    stop.kind.error?.should be_true
    stop.reason.to_s.should contain("provider down")
    # The text taken before the failure stays on the partial.
    turn.content.first.text.try(&.text).should eq("answer")
  end

  it "marks a real wire's cut-short turn failed as well" do
    events = [
      Crig::Providers::OpenAI::ResponsesFoldFixtures.event("response.output_text.delta", 1, {
        "content_index" => JSON::Any.new(0_i64),
        "delta"         => JSON::Any.new("answer"),
        "item_id"       => JSON::Any.new("msg_1"),
        "output_index"  => JSON::Any.new(0_i64),
      }),
      JSON.parse(%({"type":"response.failed","sequence_number":2,"response":{"id":"resp_1","status":"failed","error":{"code":"server_error","message":"mid-stream failure"},"model":"gpt-4o","output":[]}})),
    ]
    wire = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key")
      .responses("gpt-4o")
    frames = events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) }
    stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
      .stream(responses_wire_request)

    expect_raises(Crig::ProviderError) do
      while stream.next_item
      end
    end

    turn = stream.partial.message.not_nil!.assistant_turn.not_nil!
    turn.stop.not_nil!.kind.error?.should be_true
    turn.content.first.text.try(&.text).should eq("answer")
  end
end
