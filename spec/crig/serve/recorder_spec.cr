require "../../spec_helper"

# What a driver tells about the dispatches it serves (upstream `serve/recorder.rs`,
# #2538): the handlers it holds, each dispatch as it begins, the items of a
# streamed one when they are wanted, the output a tool published, and the answer
# it resolved to. The interface ships in `serve` and its implementation —
# `rig-cassette`'s effect log — ships beside it as
# `Crig::Cassette::EffectLog::Recorder` (feature 15B), so these cells drive the
# recorder a host would use, not a journal.
private alias Recorder = Crig::Cassette::EffectLog::Recorder
private alias RecorderKind = Crig::Effect::EffectKind
private alias RecorderId = Crig::Effect::EffectId
private alias RecorderAnswer = Crig::Effect::Outcome | Crig::ErrorReport
private alias RecorderOrigin = Crig::Serve::Origin
private alias RecorderRelayedItem = Crig::Streaming::Item(Crig::Streaming::StreamEvent)

# A recorder that overrides none of the optional half: the interface's defaults
# are a complete recorder (upstream's own note on the trait).
private class BareRecorder < Crig::Serve::Recorder
  def handlers(handlers : Array(Crig::Effect::HandlerDescriptor)) : Nil
  end

  def begin(
    id : Crig::Effect::EffectId,
    key : Crig::Effect::HandlerKey,
    kind : Crig::Effect::EffectKind,
    origin : RecorderOrigin,
  ) : Nil
  end

  def discard(id : Crig::Effect::EffectId) : Nil
  end

  def patch(id : Crig::Effect::EffectId, kind : Crig::Effect::EffectKind) : Nil
  end

  def keep_events? : Bool
    false
  end

  def event(id : Crig::Effect::EffectId, item : RecorderRelayedItem) : Nil
  end

  def origin(id : Crig::Effect::EffectId, origin : Crig::Completion::Origin) : Nil
  end

  def tool_output(id : Crig::Effect::EffectId, output : Crig::Tool::ToolResultContext) : Nil
  end

  def resolve(id : Crig::Effect::EffectId, outcome : RecorderAnswer) : Nil
  end
end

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

private def recorder_streaming_kind : RecorderKind
  request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build
  RecorderKind.completion(request, true)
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
    recorder = Recorder.new
    recorder.handlers([recorder_descriptor("echo")])
    id = RecorderId.new(1)
    kind = recorder_custom(JSON.parse(%({"a":1})))

    recorder.begin(id, recorder_key("echo"), kind, RecorderOrigin.new)
    recorder.resolve(id, recorder_outcome("hi"))

    log = recorder.log
    log.size.should eq(1)
    record = log.records.first
    record.id.should eq(id)
    record.key.should eq(recorder_key("echo"))
    record.kind.should eq(kind)
    record.parent.should be_nil
    record.scope.should be_nil
    record.tool_output.should be_nil
    record.outcome.should eq(recorder_outcome("hi"))
    recorder.header.handlers.map(&.key).should eq([recorder_key("echo")])
  end

  it "keeps a streamed dispatch's items verbatim when it wants them" do
    recorder = Recorder.keeping_stream_events
    id = RecorderId.new(2)
    recorder.begin(id, recorder_key("streamer"), recorder_streaming_kind, RecorderOrigin.new)

    started = Crig::Streaming::StreamEvent.start(
      Crig::Streaming::Part.of(0),
      Crig::Streaming::PartKind::Text,
    )
    first = Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), "he")
    second = Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), "llo")
    recorder.event(id, RecorderRelayedItem.event(started))
    recorder.event(id, RecorderRelayedItem.event(first))
    recorder.event(id, RecorderRelayedItem.event(second))
    recorder.resolve(id, recorder_outcome("hello"))

    transcript = recorder.log.records.first.events.not_nil!
    transcript.items.size.should eq(3)
    transcript.items[1].event.should eq(first)
    transcript.items[2].event.should eq(second)
  end

  it "records the request a layer patched, and forgets one it discarded" do
    recorder = Recorder.new
    first = RecorderId.new(3)
    second = RecorderId.new(4)
    recorder.begin(first, recorder_key("echo"), recorder_custom(JSON.parse(%({"a":1}))), RecorderOrigin.new)
    recorder.patch(first, recorder_custom(JSON.parse(%({"a":2}))))
    recorder.resolve(first, recorder_outcome("patched"))

    recorder.begin(second, recorder_key("echo"), recorder_custom(JSON.parse(%({"a":3}))), RecorderOrigin.new)
    recorder.discard(second)

    log = recorder.log
    log.size.should eq(1)
    record = log.records.first
    record.id.should eq(first)
    record.kind.should eq(recorder_custom(JSON.parse(%({"a":2}))))
    record.outcome.should eq(recorder_outcome("patched"))
  end

  it "records where a dispatch came from and what a tool published" do
    recorder = Recorder.new
    parent = RecorderId.new(5)
    child = RecorderId.new(6)
    output = Crig::Tool::ToolResultContext.new(
      {"slot" => JSON::Any.new("value")},
    )

    recorder.begin(child, recorder_key("tool"), recorder_custom(JSON.parse(%({}))),
      RecorderOrigin.new(parent, "run-1"))
    recorder.tool_output(child, output)
    recorder.resolve(child, recorder_outcome("done"))

    record = recorder.log.records.first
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
    bare = BareRecorder.new
    id = RecorderId.new(8)

    # A recorder that overrides none of the optional methods still serves: the
    # provider context is none, and the delivery hooks accept a call and do nothing.
    bare.adapter_context(id).should be_nil
    bare.begin_delivery_tracking
    bare.delivery(Crig::Effect::Delivery.new(1_u64, id, Crig::Effect::DeliveryKind.outcome))
    bare.unsupported_delivery("outside the boundary")
    bare.stream_error(id, Crig::Serve.cancelled)
  end
end
