require "../../spec_helper"

# The returned-reply boundary, including recording before suspended verdicts
# (ported from `tests/pull_protocol.rs`, upstream #2538). Upstream's cells drive
# `futures::executor::block_on` and poll futures by hand; the port's dispatch is a
# direct call — a `Reply` is returned rather than awaited, and `detached` calls
# replace futures — so a "suspended" verdict is a fiber blocked in a layer, and a
# "cancelled" one is the consumer abandoning that call. The observable rules the
# cells pin are unchanged: the record is the innermost handler's answer, taken
# before any verdict, and it survives a replacement, a denial and an abandoned
# consumer.
private alias PullAnswer = Crig::Serve::Serve
private alias PullReply = Crig::Serve::Reply
private alias PullPolicy = Crig::Serve::Intercept
private alias PullDecision = Crig::Serve::Decision
private alias PullVerdict = Crig::Serve::Verdict
private alias PullBox = Crig::Serve::ErasedHandler
private alias PullDispatch = Crig::Serve::Dispatch
private alias PullId = Crig::Effect::EffectId
private alias PullKind = Crig::Effect::EffectKind
private alias PullOutcome = Crig::Effect::Outcome
private alias PullAnswerValue = Crig::Effect::Outcome | Crig::ErrorReport
private alias PullRelayed = Crig::Streaming::Relayed
private alias PullItem = Crig::Streaming::Item(Crig::Streaming::StreamEvent)
private alias PullEvent = Crig::Streaming::StreamEvent

private def pull_kind(payload : JSON::Any) : PullKind
  PullKind.custom("proof", payload)
end

private def pull_custom(payload : String) : JSON::Any
  JSON.parse(payload)
end

private def pull_descriptor(key : String = "proof") : Crig::Effect::HandlerDescriptor
  Crig::Effect::HandlerDescriptor.new(
    Crig::Effect::HandlerKey.from(key),
    Crig::Effect::FamilyDescriptor.custom("proof"),
  )
end

# The handler the upstream cells use: a custom effect answered with its own
# payload, or a written completion when the dispatch asked for a stream.
private class PullEcho < PullAnswer
  def initialize(@streaming : Bool = false)
  end

  def descriptor : Crig::Effect::HandlerDescriptor
    pull_descriptor
  end

  def serve(kind : PullKind, dispatch : PullDispatch) : PullReply
    # The scope a driver lent rides the dispatch into the handler.
    if scope = dispatch.scope(String)
      scope.should eq("scope")
    end
    return written if @streaming

    payload = kind.payload || JSON::Any.new(nil)
    PullReply.outcome(PullOutcome.custom(payload))
  end

  private def written : PullReply
    PullReply.written(Crig::Completion::Origin.new("test.api", "proof", "model")) do |writer|
      writer.text("original")
      writer.finish(Crig::Operation::Finish.new)
    end
  end
end

# A handler whose unary answer carries an image: a reply projection has no stream
# block for one, so the record is the only place it survives.
private class PullImage < PullAnswer
  getter response : Crig::Completion::CompletionResponse(JSON::Any)

  def initialize
    @response = Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.image_base64("aW1hZ2U=")],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "proof",
    )
  end

  def descriptor : Crig::Effect::HandlerDescriptor
    pull_descriptor
  end

  def serve(kind : PullKind, dispatch : PullDispatch) : PullReply
    PullReply.outcome(PullOutcome.completion(@response))
  end
end

# An empty reply: the origin ends without a terminal record.
private class PullEmptyStream
  include Iterator(PullRelayed)

  def initialize
  end

  def next : PullRelayed | Iterator::Stop
    Iterator::Stop::INSTANCE
  end
end

private class PullEmpty < PullAnswer
  def descriptor : Crig::Effect::HandlerDescriptor
    pull_descriptor("empty")
  end

  def serve(kind : PullKind, dispatch : PullDispatch) : PullReply
    PullReply.stream(PullEmptyStream.new)
  end
end

# What a policy decides, and the gate a suspended verdict waits on.
private class PullProbe < PullPolicy
  def initialize(
    @label : String,
    @before : Proc(PullKind, PullDecision) = ->(_kind : PullKind) { PullDecision.proceed },
    @after : Proc(PullAnswerValue, PullVerdict) = ->(_answer : PullAnswerValue) : PullVerdict { PullVerdict.keep },
    @gate : Channel(Nil)? = nil,
    @calls : PullCounter? = nil,
  )
  end

  def name : String
    @label
  end

  def before(id : PullId, kind : PullKind) : PullDecision
    @before.call(kind)
  end

  def after(id : PullId, kind : PullKind, answer : PullAnswerValue) : PullVerdict
    if calls = @calls
      calls.calls += 1
    end
    if gate = @gate
      gate.receive
    end
    @after.call(answer)
  end
end

# How many verdicts a suspended layer has taken. A class, not an `Atomic`: a
# struct would be copied into the closure that increments it.
private class PullCounter
  property calls = 0
end

# A recorder's view of one dispatch.
private class PullSeen < Crig::Serve::Observe
  property outcomes = [] of PullAnswerValue
  property events = [] of PullItem
  property discarded = 0
  property patched = [] of PullKind

  def outcome(outcome : PullAnswerValue) : Nil
    @outcomes << outcome
  end

  def keep_events? : Bool
    true
  end

  def event(item : PullItem) : Nil
    @events << item
  end

  def origin(origin : Crig::Completion::Origin) : Nil
  end

  def discard(layer : String) : Nil
    @discarded += 1
  end

  def patch(kind : PullKind) : Nil
    @patched << kind
  end
end

private def pull_unary(handler : PullBox, kind : PullKind, seen : PullSeen, scope : String? = nil) : PullAnswerValue
  dispatch = PullDispatch.new(PullId.from_raw(1_u64), false).with_observer(seen)
  dispatch.with_scope(scope.as(String)) if scope
  handler.handle(kind, dispatch).into_outcome
end

private def pull_custom_answer(answer : PullAnswerValue) : JSON::Any?
  answer.as(PullOutcome).custom
end

# The text a recorded answer carries: a custom outcome's payload, or a written
# completion's text. Both legs record the handler's own answer, which is the
# custom payload for a unary handler and the folded completion for a written one.
private def pull_recorded(answer : PullAnswerValue, streaming : Bool) : String?
  return pull_custom_answer(answer).try(&.as_s?) unless streaming

  answer.as(PullOutcome).completion
    .try(&.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join)
end

# The events and ending a consumer reads from a streamed dispatch.
private def pull_stream(handler : PullBox, kind : PullKind, seen : PullSeen, scope : String? = nil)
  dispatch = PullDispatch.new(PullId.from_raw(2_u64), true).with_observer(seen)
  dispatch.with_scope(scope.as(String)) if scope
  events = [] of PullRelayed
  ending = nil
  stream = handler.handle(kind, dispatch).into_stream
  begin
    loop do
      item = stream.next
      break if item.is_a?(Iterator::Stop)

      events << item.as(PullRelayed)
    end
  rescue error : Crig::ProviderError
    ending = error.report
  end
  {events, ending}
end

# Yield until `condition` holds, so a fiber blocked in a layer is provably
# suspended before the spec asserts on what has already been recorded.
private def pull_until(& : -> Bool) : Nil
  10_000.times do
    return if yield
    Fiber.yield
  end
  raise "the fiber never reached the expected state"
end

describe "the returned-reply boundary" do
  it "preserves the innermost answer through nested patches and verdicts" do
    seen = PullSeen.new
    inner = PullProbe.new(
      "inner",
      before: ->(_kind : PullKind) { PullDecision.patch(pull_kind(pull_custom(%("inner")))) },
      after: ->(_answer : PullAnswerValue) : PullVerdict {
        PullVerdict.replace(PullOutcome.custom(pull_custom(%("replacement"))))
      },
    )
    outer = PullProbe.new(
      "outer",
      before: ->(_kind : PullKind) { PullDecision.patch(pull_kind(pull_custom(%("outer")))) },
    )
    handler = PullBox.new(PullEcho.new).layered(inner).layered(outer)

    answer = pull_unary(handler, pull_kind(pull_custom(%("input"))), seen, scope: "scope")

    # The consumer receives the innermost layer's replacement...
    pull_custom_answer(answer).should eq(pull_custom(%("replacement")))
    # ...while the record holds what the innermost handler served, once.
    seen.patched.size.should eq(2)
    seen.outcomes.size.should eq(1)
    pull_custom_answer(seen.outcomes.first).should eq(pull_custom(%("inner")))
  end

  it "discards the exchange on a nested denial and on an invalid patch" do
    [
      PullDecision.deny("no"),
      PullDecision.patch(PullKind.tool_call("wrong", "{}")),
    ].each do |decision|
      seen = PullSeen.new
      gate = PullProbe.new("gate", before: ->(_kind : PullKind) { decision })
      handler = PullBox.new(PullEcho.new).layered(gate).layered(PullProbe.new("keep"))

      answer = pull_unary(handler, pull_kind(JSON::Any.new(nil)), seen)

      answer.should be_a(Crig::ErrorReport)
      seen.discarded.should eq(1)
      seen.outcomes.should be_empty
    end
  end

  it "records the original answer while a verdict is suspended, and keeps it" do
    # A suspended reply: the layer's verdict waits on a gate while the consumer
    # already holds a record. Resuming delivers the replacement; abandoning the
    # call leaves that record alone. Crystal has no future to drop, so "resume"
    # is a released gate and "cancel" is a gate released to a consumer that never
    # reads the answer.
    [{false, true}, {false, false}, {true, true}, {true, false}].each do |(streaming, resume)|
      gate = Channel(Nil).new
      calls = PullCounter.new
      blocker = PullProbe.new(
        "gate",
        after: ->(_answer : PullAnswerValue) : PullVerdict {
          PullVerdict.replace(Crig::ErrorReport.new(Crig::ErrorKind::Denied, "replacement"))
        },
        gate: gate,
        calls: calls,
      )
      seen = PullSeen.new
      handler = PullBox.new(PullEcho.new(streaming)).layered(blocker).layered(PullProbe.new("keep"))
      done = Channel(PullAnswerValue).new(1)
      events = [] of PullRelayed
      # The pulls before the verdict are delivered without a reader; only the
      # verdict itself is what the spec waits on.
      pulled = Channel(Nil).new(64)

      if streaming
        stream = handler.handle(
          pull_kind(pull_custom(%("original"))),
          pull_dispatch(seen, streaming: true),
        ).into_stream
        spawn do
          begin
            loop do
              item = stream.next
              break if item.is_a?(Iterator::Stop)

              events << item.as(PullRelayed)
              pulled.send(nil)
            end
            done.send(PullOutcome.custom(pull_custom(%("ended"))))
          rescue error : Crig::ProviderError
            done.send(error.report)
          end
        end
        # Let the pulls before the verdict run; the terminal pull waits in the
        # layer's `after`.
        pull_until { events.any? { |event| event.item.try(&.event).try(&.event.end?) } }
      else
        spawn do
          done.send(handler.handle(
            pull_kind(pull_custom(%("original"))),
            pull_dispatch(seen),
          ).into_outcome)
        end
      end

      pull_until { calls.calls == 1 }
      # The record already holds the handler's own answer, before the verdict.
      seen.outcomes.size.should eq(1)
      pull_recorded(seen.outcomes.first, streaming).should eq("original")

      gate.send(nil)
      if resume
        answer = done.receive
        answer.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Denied)
      end
      # Either way the record is unchanged: one answer, the handler's own.
      2.times { Fiber.yield }
      seen.outcomes.size.should eq(1)
      pull_recorded(seen.outcomes.first, streaming).should eq("original")
    end
  end

  it "keeps a unary image in the record through a stream projection and replacement" do
    seen = PullSeen.new
    image = PullImage.new
    replacer = PullProbe.new(
      "cut",
      after: ->(_answer : PullAnswerValue) : PullVerdict {
        PullVerdict.replace(Crig::ErrorReport.new(Crig::ErrorKind::Denied, "replacement"))
      },
    )
    handler = PullBox.new(image).layered(replacer)

    events, ending = pull_stream(handler, pull_kind(JSON::Any.new(nil)), seen)

    # The projected answer reaches the consumer as the image event it ends with...
    image_ended = events.any? do |relayed|
      event = relayed.item.try(&.event)
      next false unless event && event.event.end?

      content = event.content
      content ? content.kind.image? : false
    end
    image_ended.should be_true
    # ...while the error the layer replaced it with ends the stream.
    ending.not_nil!.kind.should eq(Crig::ErrorKind::Denied)
    # The record is the handler's own answer, and its projection ended with the
    # image part.
    seen.outcomes.size.should eq(1)
    recorded = seen.outcomes.first.as(PullOutcome).completion
    recorded.should_not be_nil
    recorded.not_nil!.choice.first.kind.image?.should be_true
    last = seen.events.last
    last.to_json.should contain(%("event":"end"))
    last.to_json.should contain("image")
  end

  it "records a ready answer without claiming delivery" do
    seen = PullSeen.new
    handler = PullBox.new(PullEcho.new)
    dispatch = pull_dispatch(seen)

    reply = handler.handle(pull_kind(pull_custom(%("original"))), dispatch)
    # The consumer never collects the reply.
    reply.close

    seen.outcomes.size.should eq(1)
    pull_custom_answer(seen.outcomes.first).should eq(pull_custom(%("original")))
  end

  it "reports a dropped sink and a late resolution" do
    resolver, waiting = Crig::Serve.deferred
    resolver.abandon
    failure = waiting.take
    failure.as(Crig::ErrorReport).message.should eq(
      "the handler dropped its outcome sink without answering"
    )

    resolver, waiting = Crig::Serve.deferred
    waiting.close
    resolver.closed?.should be_true
    expect_raises(Crig::Serve::SinkClosed) do
      resolver.resolve(PullOutcome.custom(JSON::Any.new(nil)))
    end
  end

  it "does not repoll an exhausted non-fused stream" do
    handler = PullBox.new(PullEmpty.new).layered(PullProbe.new("keep"))
    stream = handler.handle(
      PullKind.custom("empty", JSON::Any.new(nil)),
      pull_dispatch(PullSeen.new, streaming: true),
    ).into_stream

    error = expect_raises(Crig::ProviderError) { stream.next }
    error.report.message.should eq(Crig::Serve.stream_truncated.message)
    stream.next.should be_a(Iterator::Stop)
  end
end

# One dispatch with a recording observer.
private def pull_dispatch(seen : PullSeen, streaming : Bool = false) : PullDispatch
  PullDispatch.new(PullId.from_raw(3_u64), streaming).with_observer(seen)
end
