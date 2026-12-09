require "../../spec_helper"

# A stored observation trace's full-width values (the 14B deferral, closed by
# 14F): the pin's `AdapterUsage` counters are `Option<u64>`, so a stored trace
# holds a count up to `u64::MAX`. Every layer from the trace down to the usage
# snapshot reads its fields from their own tokens (`StoredObject`), so the value
# round-trips exactly instead of narrowing through `JSON::Any`.
private alias WidthTrace = Crig::Observe::ObservationTrace
private alias WidthObservation = Crig::Observe::Observation
private alias WidthAction = Crig::Observe::Action
private alias WidthAdapterObservation = Crig::Observe::AdapterObservation
private alias WidthAdapterEvent = Crig::Observe::AdapterEvent
private alias WidthUsage = Crig::Observe::AdapterUsage
private alias WidthSubject = Crig::Observe::Subject
private alias WidthStage = Crig::Observe::Stage
private alias WidthEmitter = Crig::Observe::Emitter

private def width_trace : WidthTrace
  usage = WidthUsage.new(input_tokens: UInt64::MAX, output_tokens: 0_u64)
  observation = WidthAdapterObservation.new(
    operation: "call-1",
    attempt: 1_u64,
    event: WidthAdapterEvent.usage(usage),
  )
  WidthTrace.new(
    [
      WidthObservation.new(
        WidthSubject.scoped("run-1"),
        WidthStage::Handler,
        WidthEmitter.named("rig-core/adapter"),
        WidthAction.adapter(observation),
        seq: UInt64::MAX,
        at: Time::Span.new(seconds: 1_i64, nanoseconds: 500),
      ),
    ],
    session: "run-1",
    dropped: UInt64::MAX - 1,
    finalized: true,
  )
end

describe "a stored observation trace's full-width values" do
  it "round-trips a usage count, a sequence position and a drop count" do
    trace = width_trace

    restored = WidthTrace.from_json(trace.to_json)
    restored.should eq(trace)
    restored.session.should eq("run-1")
    restored.dropped.should eq(UInt64::MAX - 1)
    restored.finalized?.should be_true

    observation = restored.observations.first
    observation.seq.should eq(UInt64::MAX)
    observation.at.should eq(trace.observations.first.at)

    usage = observation.action.adapter.not_nil!.event.usage.not_nil!
    usage.input_tokens.should eq(UInt64::MAX)
    # A reported zero stays a reported zero.
    usage.output_tokens.should eq(0_u64)
    restored.to_json.should eq(trace.to_json)
  end

  it "round-trips the trace the log produced" do
    trace = width_trace
    log = Crig::Observe::ObservationLog.new
    trace.observations.each { |observation| log.observe(observation) }

    restored = WidthTrace.from_json(log.trace.to_json)
    restored.should eq(log.trace)
  end
end
