require "../../spec_helper"

# An answer owned by an outside responder (upstream `serve::deferred`/`Resolver`,
# #2538): one shot, consumed once, and closed when either side walks away. Crystal
# has no futures, so the *awaiting* half is the divergence `HandlerFuture` already
# records — a synchronous `serve` has nothing to suspend — while the rendezvous
# itself is real and keeps upstream's three rules.
private alias DeferredAnswer = Crig::Serve::Answer
private alias DeferredResolver = Crig::Serve::Resolver
private alias DeferredSink = Crig::Serve::SinkClosed
private alias DeferredValue = Crig::Effect::Outcome | Crig::ErrorReport

private def deferred_outcome(text : String) : DeferredValue
  Crig::Effect::Outcome.completion(
    Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text(text)],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "mock",
    ),
  )
end

private def deferred_text(answer : DeferredValue) : String
  response = answer.as(Crig::Effect::Outcome).completion
  raise "expected a completion outcome" unless response

  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

describe "a deferred answer" do
  it "is handed over once, and read once" do
    resolver, answer = Crig::Serve.deferred

    answer.available?.should be_false
    resolver.resolve(deferred_outcome("hi"))
    answer.available?.should be_true

    taken = answer.take
    raise "expected an answer" unless taken
    deferred_text(taken).should eq("hi")
    # The hand-over is one shot: nothing is left to take.
    answer.take.should be_nil
  end

  # A late answer is discarded rather than delivered: the responder learns that
  # nobody waits for it any more.
  it "reports a second answer as a closed sink" do
    resolver, answer = Crig::Serve.deferred
    resolver.resolve(deferred_outcome("first"))

    expect_raises(DeferredSink) { resolver.resolve(deferred_outcome("second")) }
    taken = answer.take
    raise "expected an answer" unless taken
    deferred_text(taken).should eq("first")
  end
end

describe "a deferred answer whose handler gave up" do
  it "tells the responder that nobody waits any more" do
    resolver, answer = Crig::Serve.deferred

    resolver.closed?.should be_false
    answer.close

    resolver.closed?.should be_true
    expect_raises(DeferredSink) { resolver.resolve(deferred_outcome("late")) }
  end
end

describe "a responder that never answers" do
  # Dropping the responder is the established failure, not an empty answer.
  it "leaves the failure the handler reads" do
    resolver, answer = Crig::Serve.deferred
    resolver.abandon

    report = answer.take
    raise "expected the established failure" unless report

    failure = report.as(Crig::ErrorReport)
    failure.kind.should eq(Crig::ErrorKind::Internal)
    failure.message.should eq("the handler dropped its outcome sink without answering")
    failure.retryable?.should be_false
  end

  it "keeps a delivered answer over a later drop" do
    resolver, answer = Crig::Serve.deferred
    resolver.resolve(deferred_outcome("answered"))
    resolver.abandon

    taken = answer.take
    raise "expected an answer" unless taken
    deferred_text(taken).should eq("answered")
  end
end
