require "../../../spec_helper"

# The effect-log recorder (upstream `EffectLogRecorder`): the implementation the
# packaging decision withheld, now the log a host records. Cells follow
# `crates/rig-cassette/src/effect_log/tests.rs`, plus the streamed half the pin's
# recorder documents.
private alias Recorder = Crig::Cassette::EffectLog::Recorder
private alias Kind = Crig::Effect::EffectKind
private alias Id = Crig::Effect::EffectId
private alias Key = Crig::Effect::HandlerKey
private alias Outcome = Crig::Effect::Outcome
private alias Delivery = Crig::Effect::Delivery
private alias DeliveryKind = Crig::Effect::DeliveryKind
private alias Origin = Crig::Serve::Origin

private def completion_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build
end

private def custom_kind(label : String = "test", payload : String = %({"ask":1})) : Kind
  Kind.custom(label, JSON.parse(payload))
end

private def streaming_completion : Kind
  Kind.completion(completion_request, true)
end

private def stream_start : Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
    Crig::Streaming::StreamEvent.start(
      Crig::Streaming::Part.of(0),
      Crig::Streaming::PartKind::Text,
    ),
  )
end

private def stream_item(text : String) : Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
    Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), text),
  )
end

describe Recorder do
  # upstream `taking_resolved_records_releases_delivery_history_but_keeps_in_flight_batches`
  it "releases the delivery history of taken records and keeps the batches in flight" do
    recorder = Recorder.new
    recorder.begin_delivery_tracking
    stream = Id.from_raw(100)
    recorder.begin(stream, Key.from("stream"), streaming_completion, Origin.default)
    recorder.delivery(Delivery.new(1_u64, stream, DeliveryKind.stream(1)))

    (0_u64...4_u64).each do |n|
      id = Id.from_raw(n)
      recorder.begin(id, Key.from("custom"), custom_kind, Origin.default)
      recorder.delivery(Delivery.new(n + 2, id, DeliveryKind.outcome))
      recorder.resolve(id, Outcome.custom(JSON.parse(n.to_s)))

      taken = recorder.take
      taken.header.deliveries.not_nil!.size.should eq(1)
      taken.header.deliveries.not_nil![0].id.should eq(id)
      retained = recorder.header.deliveries.not_nil!
      retained.size.should eq(1)
      retained[0].id.should eq(stream)
    end

    recorder.delivery(Delivery.new(6_u64, stream, DeliveryKind.outcome))
    recorder.resolve(stream, Crig::ErrorReport.new(Crig::ErrorKind::Response, "closed"))

    final = recorder.take
    final.header.deliveries.not_nil!.size.should eq(2)
    recorder.header.deliveries.not_nil!.should be_empty
    recorder.in_flight.should eq(0)
  end

  # upstream `discarded_records_do_not_retain_earlier_or_later_delivery_history`
  it "retains no delivery history for a discarded dispatch, whichever side it was on" do
    recorder = Recorder.new
    recorder.begin_delivery_tracking

    (0_u64...4_u64).each do |n|
      id = Id.from_raw(n)
      recorder.begin(id, Key.from("denied"), custom_kind, Origin.default)
      delivery = Delivery.new(n, id, DeliveryKind.outcome)
      recorder.delivery(delivery)
      recorder.discard(id)
      # The outcome observer can run after a layer discarded.
      recorder.delivery(delivery)

      recorder.take.records.should be_empty
      recorder.header.deliveries.not_nil!.should be_empty
    end
  end

  # upstream `stream_error_metadata_is_validated_and_released_with_its_records`
  it "records a kept stream's error positions and releases them with the record" do
    recorder = Recorder.keeping_stream_events
    {false, true}.each do |discarded|
      id = Id.from_raw(discarded ? 1_u64 : 0_u64)
      recorder.begin(id, Key.from("stream"), streaming_completion, Origin.default)
      error = Crig::ErrorReport.new(Crig::ErrorKind::Response, "error item")
      recorder.stream_error(id, error)

      if discarded
        recorder.discard(id)
        recorder.stream_error(id, error)
        recorder.header.stream_errors.should be_empty
      else
        recorder.resolve(id, error)
        log = recorder.take
        log.header.stream_errors[id][0].item.should eq(0)
        Crig::Cassette::EffectLog::Replayer.check_header(log)

        log.tail(1).header.stream_errors.should be_empty
        recorder.header.stream_errors.should be_empty

        invalid = Crig::Cassette::EffectLog::Log.new(log.header.copy, log.records.dup)
        invalid.header.stream_errors[id][0] = Crig::Cassette::EffectLog::RecordedStreamError.new(
          99,
          Crig::ErrorReport.new(Crig::ErrorKind::Response, "error item"),
        )
        refusal = expect_raises(Crig::ProviderError) { Crig::Cassette::EffectLog::Replayer.check_header(invalid) }
        refusal.report.message.should contain("positions")

        empty = Crig::Cassette::EffectLog::Log.new(log.header.copy, [] of Crig::Effect::EffectRecord)
        refusal = expect_raises(Crig::ProviderError) { Crig::Cassette::EffectLog::Replayer.check_header(empty) }
        refusal.report.message.should contain("kept stream")
      end
    end
  end

  # upstream `the_recorder_finds_the_newest_slot_first`
  it "finds the newest slot first" do
    recorder = Recorder.new
    id = Id.from_raw(7)
    recorder.begin(id, Key.from("k"), custom_kind("test:probe"), Origin.default)
    recorder.begin(id, Key.from("k"), custom_kind("test:probe"), Origin.default)

    recorder.resolve(id, Outcome.custom(JSON.parse(%("newest"))))

    log = recorder.take
    log.records.size.should eq(1)
    recorder.in_flight.should eq(1)
  end

  it "keeps a streamed dispatch's items and origin only when asked to" do
    kept = Recorder.keeping_stream_events
    id = Id.from_raw(3)
    kept.begin(id, Key.from("model"), streaming_completion, Origin.default)
    kept.origin(id, Crig::Completion::Origin.new("test.api", "mock", "model"))
    kept.event(id, stream_start)
    kept.event(id, stream_item("hel"))
    kept.event(id, stream_item("lo"))
    kept.resolve(id, Crig::ErrorReport.new(Crig::ErrorKind::Response, "cut short"))

    record = kept.take.records[0]
    record.events.not_nil!.size.should eq(3)
    record.stream_origin.not_nil!.provider.should eq("mock")

    folded = Recorder.new
    folded.begin(id, Key.from("model"), streaming_completion, Origin.default)
    folded.event(id, stream_start)
    folded.event(id, stream_item("hello"))
    folded.origin(id, Crig::Completion::Origin.new("test.api", "mock", "model"))
    folded.resolve(id, Crig::ErrorReport.new(Crig::ErrorKind::Response, "cut short"))

    folded_record = folded.take.records[0]
    folded_record.events.should be_nil
    folded_record.stream_origin.should be_nil
  end

  it "describes a handler again in place, and lists a new one after it" do
    recorder = Recorder.new
    first = Crig::Effect::HandlerDescriptor.new(Key.from("model"), Crig::Effect::FamilyDescriptor.memory)
    renamed = Crig::Effect::HandlerDescriptor.new(Key.from("model"), Crig::Effect::FamilyDescriptor.retrieve)
    second = Crig::Effect::HandlerDescriptor.new(Key.from("tool:add"), Crig::Effect::FamilyDescriptor.memory)

    recorder.handlers([first])
    recorder.handlers([renamed, second])

    header = recorder.header
    header.handlers.map(&.key.as_str).should eq(["model", "tool:add"])
    header.handlers[0].family.family.should eq(Crig::Effect::EffectFamily::Retrieve)
  end
end
