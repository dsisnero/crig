require "../../spec_helper"

# What a driver tells about the dispatches it serves (upstream `serve/recorder.rs`,
# #2538): the handlers it holds, each dispatch as it begins, the items of a
# streamed one when they are wanted, the output a tool published, and the answer
# it resolved to. Upstream's only implementations are the agent bus and the
# cassette effect log, neither of which is this port's parity target, so what is
# ported is the **interface** — plus a journal under `spec/support/` that proves it
# can write the port's wire form, `EffectRecord`.
#
# The packaging decision (`plans/v43.md`, dated **Packaging decisions**) is what
# makes this an interface with no implementation: a host that wants a log
# implements it, and a recording here is otherwise the cassette harness.
private alias RecorderKind = Crig::Effect::EffectKind
private alias RecorderId = Crig::Effect::EffectId
private alias RecorderAnswer = Crig::Effect::Outcome | Crig::ErrorReport
private alias RecorderOrigin = Crig::Serve::Origin
private alias RecorderRelayedItem = Crig::Streaming::Item(Crig::Streaming::StreamEvent)

private def recorder_custom(payload : JSON::Any) : RecorderKind
  RecorderKind.custom("test", payload)
end

private def recorder_key(label : String) : Crig::Effect::HandlerKey
  Crig::Effect::HandlerKey.from(label)
end

private def recorder_descriptor(label : String) : Crig::Effect::HandlerDescriptor
  Crig::Effect::HandlerDescriptor.new(
    recorder_key(label),
    Crig::Effect::FamilyDescriptor.custom(label),
  )
end

private def recorder_outcome(text : String) : RecorderAnswer
  Crig::Effect::Outcome.completion(
    Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text(text)],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "mock",
    ),
  )
end

describe "a recorder" do
  it "records one dispatch from begin to resolve" do
    journal = Crig::Serve::Journal.new
    journal.handlers([recorder_descriptor("echo")])
    id = RecorderId.new(1)
    kind = recorder_custom(JSON.parse(%({"a":1})))

    journal.begin(id, recorder_key("echo"), kind, RecorderOrigin.new)
    journal.resolve(id, recorder_outcome("hi"))

    journal.records.size.should eq(1)
    record = journal.records.first
    record.id.should eq(id)
    record.key.should eq(recorder_key("echo"))
    record.kind.should eq(kind)
    record.parent.should be_nil
    record.scope.should be_nil
    record.tool_output.should be_nil
    record.outcome.should eq(recorder_outcome("hi"))
    journal.handlers_seen.map(&.key).should eq([recorder_key("echo")])
  end

  it "keeps a streamed dispatch's items verbatim when it wants them" do
    journal = Crig::Serve::Journal.new
    id = RecorderId.new(2)
    journal.keep_events = true
    journal.begin(id, recorder_key("streamer"), recorder_custom(JSON.parse(%({}))), RecorderOrigin.new)

    started = Crig::Streaming::StreamEvent.start(
      Crig::Streaming::Part.new(0),
      Crig::Streaming::PartKind::Text,
    )
    first = Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.new(0), "he")
    second = Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.new(0), "llo")
    journal.event(id, RecorderRelayedItem.event(started))
    journal.event(id, RecorderRelayedItem.event(first))
    journal.event(id, RecorderRelayedItem.event(second))
    journal.resolve(id, recorder_outcome("hello"))

    record = journal.records.first
    transcript = record.events.not_nil!
    transcript.items.size.should eq(3)
    transcript.items[1].event.should eq(first)
    transcript.items[2].event.should eq(second)
  end

  it "records the request a layer patched, and forgets one it discarded" do
    journal = Crig::Serve::Journal.new
    first = RecorderId.new(3)
    second = RecorderId.new(4)
    journal.begin(first, recorder_key("echo"), recorder_custom(JSON.parse(%({"a":1}))), RecorderOrigin.new)
    journal.patch(first, recorder_custom(JSON.parse(%({"a":2}))))
    journal.resolve(first, recorder_outcome("patched"))

    journal.begin(second, recorder_key("echo"), recorder_custom(JSON.parse(%({"a":3}))), RecorderOrigin.new)
    journal.discard(second)

    journal.records.size.should eq(1)
    record = journal.records.first
    record.id.should eq(first)
    record.kind.should eq(recorder_custom(JSON.parse(%({"a":2}))))
    record.outcome.should eq(recorder_outcome("patched"))
  end

  it "records where a dispatch came from and what a tool published" do
    journal = Crig::Serve::Journal.new
    parent = RecorderId.new(5)
    child = RecorderId.new(6)
    output = Crig::Tool::ToolResultContext.new(
      {"slot" => JSON::Any.new("value")},
    )

    journal.begin(child, recorder_key("tool"), recorder_custom(JSON.parse(%({}))),
      RecorderOrigin.new(parent, "run-1"))
    journal.tool_output(child, output)
    journal.resolve(child, recorder_outcome("done"))

    record = journal.records.first
    record.parent.should eq(parent)
    record.scope.should eq("run-1")
    record.tool_output.should eq(output)
  end

  it "has an origin with nothing recorded, and states the same origin twice" do
    empty = RecorderOrigin.new
    empty.parent.should be_nil
    empty.scope.should be_nil
    RecorderOrigin.default.should eq(empty)

    origin = RecorderOrigin.new(RecorderId.new(7), "program")
    origin.should_not eq(empty)
    origin.should eq(RecorderOrigin.new(RecorderId.new(7), "program"))
  end

  it "leaves the optional half to the impl: no context, no delivery tracking" do
    journal = Crig::Serve::Journal.new
    id = RecorderId.new(8)

    # A recorder that overrides none of the optional methods still serves: the
    # provider context is none, and the delivery hooks accept a call and do nothing.
    journal.adapter_context(id).should be_nil
    journal.begin_delivery_tracking
    journal.delivery(Crig::Effect::Delivery.new(1_u64, id, Crig::Effect::DeliveryKind.outcome))
    journal.unsupported_delivery("outside the boundary")
    journal.stream_error(id, Crig::Serve.cancelled)
  end
end
