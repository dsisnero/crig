require "../../spec_helper"

# A completion re-emitted as the events a stream would have carried (upstream
# `operation::completion::events_of`, crate-private there, #2538): the parts a
# writer would publish for the reply, in the order they were assembled, so a
# recorded response can be replayed as the stream it came from.
private def events_response(
  choice : Array(Crig::Completion::AssistantContent),
  provider : String = "mock",
) : Crig::Completion::CompletionResponse(JSON::Any)
  Crig::Completion::CompletionResponse(JSON::Any).new(
    choice,
    Crig::Completion::Usage.new,
    JSON.parse(%({})),
    provider: provider,
  )
end

describe Crig::Operation::Completion do
  it "re-emits each part the reply was assembled from" do
    response = events_response([Crig::Completion::AssistantContent.text("hi")])

    events = Crig::Operation::Completion.events_of(response).compact_map(&.event)

    events.map(&.event).should eq([
      Crig::Streaming::StreamEvent::Kind::Start,
      Crig::Streaming::StreamEvent::Kind::Text,
      Crig::Streaming::StreamEvent::Kind::End,
    ])
    # One part, opened as text, grown by the fragment, ended with the content
    # the reply holds.
    events.each { |event| event.part.index.should eq(0) }
    events[0].part_kind.should eq(Crig::Streaming::PartKind::Text)
    events[1].text.should eq("hi")
    events[2].content.try(&.text).try(&.text).should eq("hi")
  end

  # A tool call the provider sent in one piece keeps the id it was built with —
  # a local id when the reply had none — and the arguments it carries.
  it "keeps a tool call's identity through re-emission" do
    call = Crig::Completion::AssistantContent.tool_call("", "sum", JSON.parse(%({"a":1})))
    response = events_response([call])
    call_id = call.tool_call.try(&.id) || raise "expected a tool call"

    events = Crig::Operation::Completion.events_of(response).compact_map(&.event)
    content = events.last.content
    reemitted = content.try(&.tool_call)

    reemitted.should_not be_nil
    reemitted.try(&.id).should eq(call_id)
    call_id.wire.should_not be_empty
    reemitted.try(&.function.name).should eq("sum")
    reemitted.try(&.function.arguments).should eq(JSON.parse(%({"a":1})))
  end

  # Every item a completion emits reads back on its own (upstream #2723,
  # `operation/completion/tests.rs::every_item_the_writer_emits_reads_back_on_its_own`):
  # a relayed stream is newline-delimited, so a client decodes one item per line,
  # and each line survives a round trip unchanged.
  it "reads every emitted item back on its own" do
    response = events_response([
      Crig::Completion::AssistantContent.reasoning("think"),
      Crig::Completion::AssistantContent.text("hi"),
      Crig::Completion::AssistantContent.tool_call("call_1", "sum", JSON.parse(%({"a":1}))),
    ])
    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    items << Crig::Streaming::Item(Crig::Streaming::StreamEvent).unknown(
      Crig::Streaming::UnknownPayload.new(JSON.parse(%({"type":"web_search_call","id":"ws_1"}))),
    )
    items.concat(Crig::Operation::Completion.events_of(response))

    items.any?(&.kind.unknown?).should be_true
    # The pinned whole-content writer emits each block's text before its end,
    # including a reasoning fragment for a stored reasoning block.
    items.compact_map(&.event).map(&.name).to_set.should eq(
      Set{"Start", "Text", "Reasoning", "Arguments", "End"},
    )

    items.each do |item|
      line = item.to_json
      back = Crig::Streaming::Item(Crig::Streaming::StreamEvent).from_json(line)
      back.should eq(item)
      back.to_json.should eq(line)
    end
  end
end
