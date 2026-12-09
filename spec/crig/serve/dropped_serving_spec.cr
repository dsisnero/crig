require "../../spec_helper"

# A serving that is dropped before it answers (upstream
# `serve/handler/tests.rs`'s
# `dropping_a_pending_deferred_handler_records_cancellation_and_closes_the_resolver`
# and `serve/layer/tests.rs`'s `a_dropped_layer_resolves_its_record_exactly_once`).
#
# **How the drop is stated.** Upstream polls a serving future, watches it stay
# pending, drops it, and reads what the drop left behind. This port has no futures
# — `Serve#serve` answers a `Reply` directly — so there is nothing to poll; the
# drop is a scope, and `ensure` is where Crystal can guarantee it:
# `Serve.answer` abandons a responder whose block ends without answering, and
# `Reply#consume` closes a reply whose consuming scope ends (return, break or
# raise). What the cells pin is the rule behind the drop, composed here in one
# place: the responder learns nobody waits, the record holds one cancellation and
# no second resolution, and an answered record is never turned back into a
# cancellation by a later drop.
private alias DroppedAnswer = Crig::Serve::Answer
private alias DroppedResolver = Crig::Serve::Resolver
private alias DroppedObserved = Crig::Serve::Observed
private alias DroppedDispatch = Crig::Serve::Dispatch
private alias DroppedBox = Crig::Serve::ErasedHandler
private alias DroppedKind = Crig::Effect::EffectKind
private alias DroppedId = Crig::Effect::EffectId
private alias DroppedDescriptor = Crig::Effect::HandlerDescriptor
private alias DroppedAnswerValue = Crig::Effect::Outcome | Crig::ErrorReport
private alias DroppedRelayed = Crig::Streaming::Relayed

private class DroppedSeen
  property outcomes = [] of DroppedAnswerValue
end

private class DroppedObserver < Crig::Serve::Observe
  getter seen : DroppedSeen

  def initialize(@seen = DroppedSeen.new)
  end

  def outcome(outcome : DroppedAnswerValue) : Nil
    @seen.outcomes << outcome
  end

  def keep_events? : Bool
    false
  end

  def event(item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : Nil
  end

  def origin(origin : Crig::Completion::Origin) : Nil
  end

  def discard(layer : String) : Nil
  end

  def patch(kind : DroppedKind) : Nil
  end
end

private def dropped_custom : DroppedKind
  DroppedKind.custom("test", JSON.parse(%({"a":1})))
end

private def dropped_descriptor(key : String) : DroppedDescriptor
  DroppedDescriptor.new(
    Crig::Effect::HandlerKey.from(key),
    Crig::Effect::FamilyDescriptor.custom("test"),
  )
end

private def dropped_outcome(text : String) : DroppedAnswerValue
  Crig::Effect::Outcome.completion(
    Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text(text)],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "mock",
    ),
  )
end

# A streaming handler a layer sits over: one text event, then the response.
private class DroppedStreamer < Crig::Serve::Serve
  def descriptor : DroppedDescriptor
    dropped_descriptor("streamer")
  end

  def serve(kind : DroppedKind, dispatch : DroppedDispatch) : Crig::Serve::Reply
    response = dropped_outcome("hello").as(Crig::Effect::Outcome).completion.not_nil!
    events = [] of DroppedRelayed
    events << DroppedRelayed.item(
      Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
        Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), "hello"),
      ),
    )
    events << DroppedRelayed.done(response)
    Crig::Serve::Reply.stream(events.each)
  end
end

# Keeps whatever the inner handler answered.
private class DroppedKeep < Crig::Serve::Intercept
  def name : String
    "keep"
  end

  def before(id : DroppedId, kind : DroppedKind) : Crig::Serve::Decision
    Crig::Serve::Decision.proceed
  end

  def after(
    id : DroppedId,
    kind : DroppedKind,
    answer : DroppedAnswerValue,
  ) : Crig::Serve::Verdict
    Crig::Serve::Verdict.keep
  end
end

describe "a serving dropped before it answers" do
  # Upstream: the pending serving future is dropped, `resolver.is_closed()` is
  # true, a late `resolve` is `SinkClosed`, and the observer holds one
  # cancellation — with nothing after it.
  it "closes the resolver and records one cancellation" do
    resolver, answer = Crig::Serve.deferred
    seen = DroppedSeen.new
    observed = DroppedObserved.new(DroppedObserver.new(seen))

    # The consumer walked away from the pending serving: upstream drops the serving
    # future, which closes the receiving side the responder writes into.
    observed.abandon
    answer.close

    resolver.closed?.should be_true
    expect_raises(Crig::Serve::SinkClosed) { resolver.resolve(dropped_outcome("late")) }
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Cancelled)

    # A second drop is not a second resolution.
    observed.abandon
    seen.outcomes.size.should eq(1)
  end

  it "answers inside its scope, and abandons only when the scope ends unanswered" do
    resolver, answer = Crig::Serve.deferred
    Crig::Serve.answer(resolver) { |responder| responder.resolve(dropped_outcome("inside")) }

    taken = answer.take
    raise "expected an answer" unless taken

    taken.as(Crig::Effect::Outcome).completion.should_not be_nil

    # A scope that raises leaves the failure, not an unanswered dispatch.
    other, other_answer = Crig::Serve.deferred
    expect_raises(Exception, "the responder gave up") do
      Crig::Serve.answer(other) { |_responder| raise Exception.new("the responder gave up") }
    end
    failure = other_answer.take.not_nil!
    failure.as(Crig::ErrorReport).message.should contain("dropped its outcome sink")
  end

  # Upstream: a layer whose future is dropped resolves its record exactly once, and
  # a layer whose `after` is dropped mid-decision leaves the handler's answer as
  # the one resolution — no cancellation after it.
  it "resolves a layered record exactly once" do
    seen = DroppedSeen.new
    handler = DroppedBox.new(DroppedStreamer.new).layered(DroppedKeep.new)
    dispatch = DroppedDispatch.new(DroppedId.new(1), true).with_observer(DroppedObserver.new(seen))
    reply = handler.handle(dropped_custom, dispatch)

    answer = reply.into_outcome
    held = answer.as(Crig::Effect::Outcome)
    response = held.completion.not_nil!
    response.provider.should eq("mock")
    seen.outcomes.size.should eq(1)

    # The consumer's scope ends after the answer: the record already resolved, so
    # the drop adds nothing.
    reply.close
    seen.outcomes.size.should eq(1)
    seen.outcomes.first.should eq(answer)
  end
end
