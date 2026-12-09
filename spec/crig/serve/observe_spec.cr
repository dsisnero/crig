require "../../spec_helper"

# What a run records about a dispatch (upstream `serve::Observe`, #2538): the
# answer a handler gave, the events of a streamed one when they are wanted
# verbatim, and the two verdicts a layer takes on the dispatch's behalf.
private alias ServeDispatch = Crig::Serve::Dispatch
private alias ServeEffectId = Crig::Effect::EffectId
private alias ServeKind = Crig::Effect::EffectKind
private alias ServeRelayedItem = Crig::Streaming::Relayed
private alias ServeStreamItem = Crig::Streaming::Item(Crig::Streaming::StreamEvent)
private alias ServeAnswer = Crig::Effect::Outcome | Crig::ErrorReport

# One observation an observer made: a stream item and the answer it carried.
private record ServeObservation,
  item : ServeRelayedItem | Crig::ErrorReport,
  answer : ServeAnswer?

# What the spec's observers saw.
private class ServeObservedSeen
  property outcomes = [] of ServeAnswer
  property events = [] of ServeStreamItem
  property origins = [] of Crig::Completion::Origin
  property stream_errors = [] of Crig::ErrorReport
  property observations = [] of ServeObservation
  property discarded = [] of String
  property patched = [] of ServeKind
  property? keep_events = false
end

# The recording observer: everything but `stream_item` is the trait's own
# vocabulary, so an override that records nothing would hide the defaults.
private class ServeRecordingObserver < Crig::Serve::Observe
  getter seen : ServeObservedSeen

  def initialize(@seen = ServeObservedSeen.new)
  end

  def outcome(outcome : ServeAnswer) : Nil
    @seen.outcomes << outcome
  end

  def keep_events? : Bool
    @seen.keep_events?
  end

  def event(item : ServeStreamItem) : Nil
    @seen.events << item
  end

  def origin(origin : Crig::Completion::Origin) : Nil
    @seen.origins << origin
  end

  def stream_error(error : Crig::ErrorReport) : Nil
    @seen.stream_errors << error
  end

  def discard(layer : String) : Nil
    @seen.discarded << layer
  end

  def patch(kind : ServeKind) : Nil
    @seen.patched << kind
  end
end

# An observer that carries a provider witness, as a driver's does.
private class ServeProviderObserver < Crig::Serve::Observe
  def initialize(@context : Crig::Observe::AdapterContext)
  end

  def adapter_context : Crig::Observe::AdapterContext?
    @context
  end

  def outcome(outcome : ServeAnswer) : Nil
  end

  def keep_events? : Bool
    false
  end

  def event(item : ServeStreamItem) : Nil
  end

  def origin(origin : Crig::Completion::Origin) : Nil
  end

  def discard(layer : String) : Nil
  end

  def patch(kind : ServeKind) : Nil
  end
end

private def serve_observed_answer(text : String) : ServeAnswer
  Crig::Effect::Outcome.completion(
    Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text(text)],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "mock",
    ),
  )
end

private def serve_observed_item(text : String) : ServeRelayedItem
  ServeRelayedItem.item(
    ServeStreamItem.event(
      Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), text),
    ),
  )
end

describe Crig::Serve::Observed do
  it "tells an observer one answer, and nothing after it" do
    observer = ServeRecordingObserver.new
    observed = Crig::Serve::Observed.new(observer)

    observed.outcome(serve_observed_answer("first"))
    observed.outcome(serve_observed_answer("second"))
    observed.outcome(Crig::Serve.cancelled)

    observer.seen.outcomes.size.should eq(1)
    answer = observer.seen.outcomes.first.as(Crig::Effect::Outcome)
    answer.completion.try(&.text).should eq("first")
  end

  # A streamed dispatch's item and its first answer are one observation, so a
  # recorder that snapshots concurrently with a cancellation cannot split them.
  it "records a stream item with its first answer, then the items alone" do
    observer = ServeRecordingObserver.new
    observed = Crig::Serve::Observed.new(observer)

    observed.item(serve_observed_item("hi"), serve_observed_answer("hi"))
    observed.item(serve_observed_item("more"), serve_observed_answer("late"))

    # The default `stream_item` routes the answer through `outcome` once.
    observer.seen.outcomes.size.should eq(1)
  end

  # Upstream's `Drop`: an observer dropped before any answer reports that the
  # consumer cancelled. Crystal's GC finalizer is the best-effort hook, so
  # `#abandon` is the explicit path a driver and a spec take.
  it "reports cancellation when an unanswered observer is abandoned" do
    observer = ServeRecordingObserver.new
    Crig::Serve::Observed.new(observer).abandon

    observer.seen.outcomes.size.should eq(1)
    report = observer.seen.outcomes.first.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Cancelled)
    report.retryable?.should be_false
  end

  it "leaves an answered observer alone when it is abandoned" do
    observer = ServeRecordingObserver.new
    observed = Crig::Serve::Observed.new(observer)
    observed.outcome(serve_observed_answer("answered"))

    observed.abandon

    observer.seen.outcomes.size.should eq(1)
    observer.seen.outcomes.first.should be_a(Crig::Effect::Outcome)
  end

  describe "the default stream_item" do
    it "keeps events verbatim only when the observer asked for them" do
      kept = ServeObservedSeen.new
      kept.keep_events = true
      quiet = ServeObservedSeen.new
      keep = Crig::Serve::Observed.new(ServeRecordingObserver.new(kept))
      silent = Crig::Serve::Observed.new(ServeRecordingObserver.new(quiet))

      keep.item(serve_observed_item("hi"), nil)
      keep.item(Crig::Serve.cancelled, nil)
      silent.item(serve_observed_item("hi"), nil)
      silent.item(Crig::Serve.cancelled, nil)

      # A kept stream's items and its error are recorded separately...
      kept.events.size.should eq(1)
      kept.stream_errors.size.should eq(1)
      # ...and an observer that keeps no events records neither.
      quiet.events.size.should eq(0)
      quiet.stream_errors.size.should eq(0)
    end

    # A kept stream's origin is recorded before its first item: a replay cut
    # short needs it to know where it is from, which is why the trait requires
    # the callback.
    it "records a kept stream's origin, and nothing for an observer that keeps no events" do
      kept = ServeObservedSeen.new
      kept.keep_events = true
      quiet = ServeObservedSeen.new
      origin = Crig::Completion::Origin.new("example.api", "example", "example-1")

      Crig::Serve::Observed.new(ServeRecordingObserver.new(kept))
        .item(ServeRelayedItem.origin(origin), nil)
      Crig::Serve::Observed.new(ServeRecordingObserver.new(quiet))
        .item(ServeRelayedItem.origin(origin), nil)

      kept.origins.should eq([origin])
      kept.events.should be_empty
      quiet.origins.should be_empty
    end
  end
end

describe "a dispatch's observer" do
  it "takes the observer's provider context unless the caller supplied one" do
    log = Crig::Observe::ObservationLog.new
    seen = ServeObservedSeen.new
    # Both installation orders, as upstream pins: explicit always wins.
    [true, false].each do |explicit_first|
      dispatch = ServeDispatch.new(ServeEffectId.from_raw(1_u64), false)
      explicit = Crig::Observe::AdapterContext.new(log, Crig::Observe::Subject.scoped("run-1"), "explicit")
      observed = Crig::Observe::AdapterContext.new(log, Crig::Observe::Subject.scoped("run-1"), "observer")
      if explicit_first
        dispatch.with_adapter_context(explicit).with_observer(ServeProviderObserver.new(observed))
      else
        dispatch.with_observer(ServeProviderObserver.new(observed)).with_adapter_context(explicit)
      end

      dispatch.adapter_context.try(&.operation).should eq("explicit")
      dispatch.for_inner.adapter_context.try(&.operation).should eq("explicit")
      seen.outcomes.size.should eq(0)
    end
  end

  # Replacing the observer replaces only what the observer derived: a caller's
  # context survives both replacements, an observer-derived one follows the last
  # observer that had one.
  it "replaces only the context an observer derived" do
    log = Crig::Observe::ObservationLog.new
    [false, true].each do |explicit|
      dispatch = ServeDispatch.new(ServeEffectId.from_raw(1_u64), false)
      if explicit
        dispatch.with_adapter_context(
          Crig::Observe::AdapterContext.new(log, Crig::Observe::Subject.scoped("run-1"), "caller"),
        )
      end

      {"first", "replacement"}.each do |operation|
        dispatch.with_observer(
          ServeProviderObserver.new(
            Crig::Observe::AdapterContext.new(log, Crig::Observe::Subject.scoped("run-1"), operation),
          ),
        )
        dispatch.adapter_context.try(&.operation).should eq(explicit ? "caller" : operation)
      end

      dispatch.with_observer(ServeRecordingObserver.new)
      expected = explicit ? "caller" : nil
      dispatch.adapter_context.try(&.operation).should eq(expected)
    end
  end

  it "forgets a decided dispatch and tells the observer which layer decided" do
    observer = ServeRecordingObserver.new
    dispatch = ServeDispatch.new(ServeEffectId.from_raw(1_u64), false)
      .with_observer(observer)

    dispatch.discard("audit")

    observer.seen.discarded.should eq(["audit"])
    # The record is forgotten: nothing is left for the reply to observe, and
    # the abandoned observer does not report a cancellation the layer explained.
    dispatch.taken_observed.should be_nil
    observer.seen.outcomes.size.should eq(0)
  end

  it "tells the observer which kind a layer serves in its place" do
    observer = ServeRecordingObserver.new
    dispatch = ServeDispatch.new(ServeEffectId.from_raw(1_u64), false)
      .with_observer(observer)
    kind = ServeKind.custom("patched", JSON.parse(%(null)))

    dispatch.patched(kind)

    observer.seen.patched.size.should eq(1)
    observer.seen.patched.first.custom_kind.should eq("patched")
  end

  # A layer's inner dispatch runs with the observer, so the record follows the
  # handler rather than the layer: the outer dispatch has nothing left to tell.
  it "moves the observer into an inner dispatch" do
    observer = ServeRecordingObserver.new
    dispatch = ServeDispatch.new(ServeEffectId.from_raw(1_u64), false)
      .with_observer(observer)

    inner = dispatch.for_inner

    dispatch.taken_observed.should be_nil
    moved = inner.taken_observed
    moved.should_not be_nil

    moved.try(&.outcome(serve_observed_answer("inner")))
    observer.seen.outcomes.size.should eq(1)
  end
end
