require "../../spec_helper"
require "../../support/observation_comparison"

# Typed runtime and policy observations (upstream `observe`, #2502): a `Witness`
# receives facts and `ObservationLog` retains a bounded trace. Optional
# timestamps come from a host-supplied clock, never from replay identity.
private alias Observation = Crig::Observe::Observation
private alias ObservationLog = Crig::Observe::ObservationLog
private alias ObservationTrace = Crig::Observe::ObservationTrace
private alias Subject = Crig::Observe::Subject
private alias Stage = Crig::Observe::Stage
private alias Emitter = Crig::Observe::Emitter
private alias Action = Crig::Observe::Action
private alias Reason = Crig::Observe::Reason
private alias OutcomeSummary = Crig::Observe::OutcomeSummary
private alias HostAction = Crig::Observe::HostAction
private alias HandlerKey = Crig::Effect::HandlerKey
private alias EffectFamily = Crig::Effect::EffectFamily
private alias EffectId = Crig::Effect::EffectId

# A clock a spec advances by hand.
private class Ticks < Crig::Observe::Clock
  def initialize(@millis : Int64)
  end

  def advance(millis : Int64) : Nil
    @millis = millis
  end

  def elapsed : Time::Span
    Time::Span.new(nanoseconds: @millis * 1_000_000)
  end
end

private def denied(order : UInt64) : Observation
  Observation.new(
    Subject.new(
      scope: "app/run#1",
      order: order,
      key: HandlerKey.from("tool:bash"),
      family: EffectFamily::Tool,
    ),
    Stage::Gate,
    Emitter.versioned("app/steer", "1"),
    Action.denied(Reason.with_detail("denied", "refusing to delete /")),
  )
end

private struct Approval
  include JSON::Serializable
  include Crig::Observe::HostAction

  host_kind "app/approval"

  getter operation : String
  getter approved : Bool

  def initialize(@operation : String, @approved : Bool)
  end
end

describe "an observation log" do
  it "orders facts and stamps the host clock" do
    ticks = Ticks.new(5)
    log = ObservationLog.with_capacity(8).with_clock(ticks)
    log.observe(denied(0_u64))
    ticks.advance(9)
    log.observe(
      Observation.new(
        Subject.scoped("app/run#1"),
        Stage::Runtime,
        Emitter.named("rig-ecs/agent"),
        Action.ended(Reason.code("settled")),
      ),
    )

    trace = log.trace
    trace.observations.map(&.seq).should eq([0_u64, 1_u64])
    trace.observations.map(&.at).should eq([
      Time::Span.new(nanoseconds: 5_000_000),
      Time::Span.new(nanoseconds: 9_000_000),
    ])
    trace.complete?.should be_true
    trace.finalized?.should be_false

    log.finalize
    log.trace.finalized?.should be_true
  end

  it "round-trips a trace through json" do
    log = ObservationLog.new.with_session("trial-7")
    log.observe(denied(3_u64))
    log.observe(
      Observation.new(
        Subject.new(effect: EffectId.from_raw(4_u64), parent: EffectId.from_raw(1_u64)),
        Stage::Collect,
        Emitter.named("rig-ecs/bus"),
        Action.stream_truncated(
          2,
          [] of String,
          [Reason.from_report(Crig::ErrorReport.new(Crig::ErrorKind::Response, "the stream ended before its terminal record"))],
        ),
      ),
    )

    trace = log.trace
    json = trace.to_json
    back = ObservationTrace.from_json(json)
    back.should eq(trace)
    back.session.should eq("trial-7")
    json.should contain(%("stage":"gate"))
    json.should contain(%("action":"stream_truncated"))
  end

  it "counts what a full capture drops, and such a trace is never equal" do
    log = ObservationLog.with_capacity(2)
    5.times { |order| log.observe(denied(order.to_u64)) }

    trace = log.trace
    trace.observations.size.should eq(2)
    trace.dropped.should eq(3_u64)
    trace.complete?.should be_false
    # Sequence numbers keep counting past the drop, so a reader can tell where
    # the gap is.
    trace.observations.last.seq.should eq(1_u64)

    complete = ObservationLog.new
    complete.observe(denied(0_u64))
    complete.observe(denied(1_u64))

    expected_gap = Crig::Observe.compare(trace, complete.trace)
    expected_gap.should be_a(Crig::Observe::Comparison::Incomparable)
    expected_gap.as(Crig::Observe::Comparison::Incomparable).reason.code.should eq("incomplete_expected")

    actual_gap = Crig::Observe.compare(complete.trace, trace)
    actual_gap.should be_a(Crig::Observe::Comparison::Incomparable)
    actual_gap.as(Crig::Observe::Comparison::Incomparable).reason.code.should eq("incomplete_actual")
  end

  it "reopens a finalized capture when a later fact arrives, even a dropped one" do
    [0, 8].each do |capacity|
      log = ObservationLog.with_capacity(capacity)
      log.finalize
      log.trace.finalized?.should be_true

      log.observe(denied(0_u64))
      log.trace.finalized?.should be_false
      log.finalize
      log.trace.finalized?.should be_true
    end
  end

  it "keeps the first facts in a capture and the last in a ring" do
    [
      {false, 2, 2, 0_u64, 0_u64},
      {false, 3, 3, 0_u64, 0_u64},
      {false, 5, 3, 2_u64, 0_u64},
      {true, 2, 2, 0_u64, 0_u64},
      {true, 3, 3, 0_u64, 0_u64},
      {true, 5, 3, 2_u64, 2_u64},
    ].each do |(ring, fill, kept, dropped, first_seq)|
      log = ring ? ObservationLog.ring(3) : ObservationLog.with_capacity(3)
      fill.times { |index| log.observe(denied(index.to_u64)) }

      trace = log.trace
      trace.observations.size.should eq(kept)
      trace.dropped.should eq(dropped)
      trace.complete?.should eq(dropped == 0)
      trace.observations.first.seq.should eq(first_seq)

      drained = log.drain
      drained.observations.size.should eq(kept)
      drained.dropped.should eq(dropped)
      # A drain starts over: the kept facts and the dropped count reset.
      after = log.trace
      after.observations.should be_empty
      after.dropped.should eq(0_u64)

      log.observe(denied(9_u64))
      # The sequence continues across a drain.
      log.trace.observations.first.seq.should eq(fill.to_u64)
    end
  end

  it "compares on semantics and ignores measurements" do
    fast = ObservationLog.new.with_clock(Ticks.new(1))
    slow = ObservationLog.new.with_clock(Ticks.new(900))
    [fast, slow].each { |log| log.observe(denied(0_u64)) }
    Crig::Observe.compare(fast.trace, slow.trace).should be_a(Crig::Observe::Comparison::Equal)

    other = ObservationLog.new
    other.observe(denied(0_u64))
    other.observe(
      Observation.new(
        Subject.scoped("app/run#1"),
        Stage::Runtime,
        Emitter.named("rig-ecs/agent"),
        Action.ended(Reason.code("cancelled")),
      ),
    )

    longer = Crig::Observe.compare(fast.trace, other.trace)
    longer.should be_a(Crig::Observe::Comparison::Diverged)
    divergence = longer.as(Crig::Observe::Comparison::Diverged).divergence
    # A longer trace diverges at its extra fact.
    divergence.index.should eq(1)
    divergence.expected.should be_nil
    divergence.actual.try(&.action).should be_a(Crig::Observe::Action)

    changed = other.trace
    changed.observations.pop
    changed.observations[0] = Observation.new(
      changed.observations[0].subject,
      changed.observations[0].stage,
      changed.observations[0].emitter,
      Action.denied(Reason.with_detail("denied", "another reason")),
    )

    differing = Crig::Observe.compare(fast.trace, changed)
    differing.should be_a(Crig::Observe::Comparison::Diverged)
    differing.as(Crig::Observe::Comparison::Diverged).divergence.index.should eq(0)
  end

  it "carries a host action typed and named" do
    fact = Approval.new("op-1", false)
    action = fact.host_action

    action.kind.host?.should be_true
    action.host_kind.should eq("app/approval")
    Approval.from_action(action).should eq(fact)

    other = Action.host("app/other", JSON.parse("{}"))
    Approval.from_action(other).should be_nil
    expect_raises(Exception) do
      Approval.from_action(other).as(Approval)
    end
  end

  it "takes reasons and summaries from reports without inventing detail" do
    report = Crig::ErrorReport.new(Crig::ErrorKind::Cancelled, "stopped").with_retryable(false)
    reason = Reason.from_report(report)

    reason.code.should eq("cancelled")
    reason.detail.should eq("stopped")

    summary = OutcomeSummary.of(report)
    summary.error?.should be_true
    summary.reason.try(&.code).should eq("cancelled")
    summary.retryable?.should be_false

    Emitter.unknown.unknown?.should be_true
    Emitter.named("rig-ecs/bus").unknown?.should be_false
    Reason.unknown.code.should eq("unknown")

    answered = OutcomeSummary.of(
      Crig::Effect::Outcome.custom(JSON.parse("1")),
    )
    answered.ok?.should be_true
    answered.family.should eq(EffectFamily::Custom)
  end

  it "caps a truncation tail at the payload bound" do
    # `stream_truncated` cuts the tail from the front until it fits, keeping the
    # delivered count and the errors.
    tail = Array.new(2_000) { "x" * 100 }
    action = Action.stream_truncated(7, tail, [Reason.code("broken")])

    action.delivered.should eq(7)
    kept = action.tail || [] of String
    kept.size.should be < tail.size
    kept.last.should eq("x" * 100)
    (action.errors || [] of Reason).size.should eq(1)
    action.to_json.bytesize.should be <= Crig::Observe::LARGEST_PAYLOAD_BYTES + 4_096
  end
end
