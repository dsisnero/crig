require "../../spec_helper"

# The live, witness-bound context a transport emits through (upstream
# `observe::adapter::AdapterContext`, #2502): it numbers sends, binds a host
# attempt without relabeling an in-flight fact, and stops rather than reusing an
# ordinal when identity is exhausted.
private alias AdapterContext = Crig::Observe::AdapterContext
private alias AdapterAttempt = Crig::Observe::AdapterAttempt
private alias AdapterEnding = Crig::Observe::AdapterEnding
private alias AdapterEvent = Crig::Observe::AdapterEvent
private alias AdapterErrorBoundary = Crig::Observe::AdapterErrorBoundary
private alias AdapterVerdict = Crig::Observe::AdapterVerdict
private alias ObservationLog = Crig::Observe::ObservationLog
private alias Observation = Crig::Observe::Observation
private alias Subject = Crig::Observe::Subject
private alias Action = Crig::Observe::Action

# The adapter fact a logged observation carries.
private def adapter_fact(observation : Observation) : Crig::Observe::AdapterObservation
  action = observation.action
  raise "not an adapter fact" unless action.kind.adapter?

  action.adapter.as(Crig::Observe::AdapterObservation)
end

describe "an adapter context" do
  it "numbers attempts, closes once, and never repeats a response" do
    log = ObservationLog.new
    context = AdapterContext.new(log, Subject.new, "operation-1")
    first = context.begin("POST", "/models/{model}").as(AdapterAttempt)
    first.response(200)
    first.response(200)
    first.finish(AdapterEnding.decoded)
    first.abandon # already closed: a closed attempt is not closed twice

    later = context.begin("POST", "/models/{model}").as(AdapterAttempt)
    later.abandon

    trace = log.trace
    trace.observations.size.should eq(5)

    facts = trace.observations.map { |observation| adapter_fact(observation) }
    facts.map(&.attempt).should eq([1_u64, 1_u64, 1_u64, 2_u64, 2_u64])
    # The second identical response is suppressed, and the drop is recorded.
    facts[1].event.kind.response?.should be_true
    facts[3].event.kind.started?.should be_true
    facts[4].event.ending.try(&.kind.dropped?).should be_true

    ObservationLog.new.tap do |round|
      trace.observations.each { |observation| round.observe(observation) }
    end
    Crig::Observe::ObservationTrace.from_json(trace.to_json).should eq(trace)
  end

  it "shares send ordinals across host attempts without relabeling an in-flight fact" do
    log = ObservationLog.new
    operation = AdapterContext.new(log, Subject.new, "logical-call")
    first_subject = Subject.scoped("run/1")
    retry_subject = Subject.scoped("run/2")

    first = operation.for_host_attempt(first_subject, 1_u64)
    retry = operation.for_host_attempt(retry_subject, 2_u64)

    send_one = first.begin("POST", "/completion").as(AdapterAttempt)
    send_two = retry.begin("POST", "/completion").as(AdapterAttempt)
    # An adapter may send again within the same host dispatch.
    send_three = first.begin("POST", "/completion").as(AdapterAttempt)

    send_two.finish(AdapterEnding.decoded)
    send_one.finish(
      AdapterEnding.error(
        boundary: AdapterErrorBoundary::ProviderResponse,
        kind: "http",
        status: 503,
        retryable: true,
      ),
    )
    send_three.abandon

    trace = log.trace
    trace.observations.size.should eq(6)
    expected = [{1_u64, 1_u64}, {2_u64, 2_u64}, {3_u64, 1_u64}, {2_u64, 2_u64}, {1_u64, 1_u64}, {3_u64, 1_u64}]

    trace.observations.zip(expected).each do |(observation, (send, host))|
      fact = adapter_fact(observation)
      fact.operation.should eq("logical-call")
      fact.attempt.should eq(send)
      fact.host_attempt.should eq(host)
      # Each fact keeps the subject of the host attempt that made it, so a
      # concurrent retry cannot relabel an in-flight send.
      observation.subject.should eq(host == 1 ? first_subject : retry_subject)
    end

    Crig::Observe::ObservationTrace.from_json(trace.to_json).should eq(trace)

    # A different logical operation starts its own numbering and names no host
    # attempt.
    separate = AdapterContext.new(log, Subject.new, "another-call")
    separate.begin("POST", "/completion").as(AdapterAttempt).abandon
    last = adapter_fact(log.trace.observations.last)
    last.operation.should eq("another-call")
    last.attempt.should eq(1_u64)
    last.host_attempt.should be_nil
  end

  it "stops rather than wrapping or reusing an identity" do
    log = ObservationLog.new
    context = AdapterContext.new(log, Subject.new, "last-call").with_last_ordinal

    # The last ordinal is still allocatable, and it says it was the last.
    context.begin("POST", "/completion").should_not be_nil
    exhausted = log.trace.observations.map { |observation| adapter_fact(observation).event }
    exhausted.any?(&.kind.identity_exhausted?).should be_true

    # The next one is refused: no reused id, no wrapped counter, nothing sent.
    before = log.trace.observations.size
    context.begin("POST", "/completion").should be_nil
    log.trace.observations.size.should eq(before)
  end

  it "carries a verdict beside the response id it named, and never invents one" do
    log = ObservationLog.new
    attempt = AdapterContext.new(log, Subject.new, "op").begin("POST", "/completion").as(AdapterAttempt)

    # An ID-only payload must not manufacture a semantic provider event.
    attempt.provider(AdapterVerdict.new, "resp-only")
    log.trace.observations.size.should eq(1)

    attempt.provider(AdapterVerdict.new(finish_reason: "stop"), nil)
    facts = log.trace.observations.map { |observation| adapter_fact(observation) }
    facts.last.event.kind.provider?.should be_true
    # The retained id rides on the next real verdict, as analysis.
    facts.last.analysis.try(&.response_id).should eq("resp-only")
  end

  it "never reaches a serialized completion request" do
    # Upstream's `context_is_not_part_of_serialized_completion_requests`: the
    # context and its secrets are execution-local.
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hello")],
      preamble: "a local-only-secret instruction",
    )

    encoded = request.to_json
    encoded.should_not contain("observation")
    encoded.should_not contain("local-only-secret")
    Crig::Completion::Request::CompletionRequest.from_json(encoded).to_json.should eq(encoded)
  end
end

describe "diagnostic scrubbing" do
  it "normalizes both sides without persisting decoded text" do
    # Upstream's `diagnostic_comparison_normalizes_both_sides_without_persisting_decoded_text`:
    # a credential is compared in its raw and percent-decoded form, so an encoded
    # echo is redacted too — and the decoded text is never written down.
    [
      {"opaque-\nvalue", "opaque-value"},
      {"opaque-value", "opaque%2dvalue"},
      {"opaque-value", "opaque-%0Avalue"},
      {"opaque-%0Avalue", "opaque-value"},
      {"opaque%2Dvalue", "opaque%252Dvalue"},
      {"opaque%\n2Dvalue", "opaque-value"},
    ].each do |(secret, value)|
      Crig::Observe.scrub_diagnostic(value, [secret]).should eq("[redacted]")
    end

    Crig::Observe.scrub_diagnostic("ordinary", ["\n"]).should eq("ordinary")
    Crig::Observe.scrub_diagnostic("ordinary%2", [] of String).should eq("ordinary%2")
    Crig::Observe.scrub_diagnostic("%61pi_key=opaque", [] of String).should eq("[redacted]")
    Crig::Observe.scrub_diagnostic("%41" * 200, [] of String).should eq("[truncated]")
  end
end
