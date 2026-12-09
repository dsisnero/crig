require "../../spec_helper"
require "../../support/observation_comparison"

# The provider-boundary fact a handler emits (upstream `observe::adapter`,
# #2502): what one attempt did, how it closed, and the correlation that ties it
# to a logical operation without ever naming a runtime handle.
private alias AdapterObservation = Crig::Observe::AdapterObservation
private alias AdapterAnalysis = Crig::Observe::AdapterAnalysis
private alias AdapterEnding = Crig::Observe::AdapterEnding
private alias AdapterEvent = Crig::Observe::AdapterEvent
private alias AdapterVerdict = Crig::Observe::AdapterVerdict
private alias AdapterUsage = Crig::Observe::AdapterUsage
private alias AdapterErrorBoundary = Crig::Observe::AdapterErrorBoundary
private alias Action = Crig::Observe::Action
private alias Observation = Crig::Observe::Observation
private alias ObservationLog = Crig::Observe::ObservationLog
private alias Subject = Crig::Observe::Subject
private alias Stage = Crig::Observe::Stage
private alias Emitter = Crig::Observe::Emitter

describe "an adapter event's wire form" do
  it "writes each event under its own tag" do
    AdapterEvent.started("POST", "/v1/chat/completions").to_json.should eq(
      %({"event":"started","method":"POST","route":"/v1/chat/completions"}),
    )
    AdapterEvent.response(200).to_json.should eq(%({"event":"response","status":200}))
    AdapterEvent.transport_eof(7, 0).to_json.should eq(
      %({"event":"transport_eof","after":7,"partial_bytes":0}),
    )
    AdapterEvent.corrupt(3).to_json.should eq(%({"event":"corrupt","frame":3}))
    AdapterEvent.identity_exhausted.to_json.should eq(%({"event":"identity_exhausted"}))
    AdapterEvent.finished(AdapterEnding.decoded).to_json.should eq(
      %({"event":"finished","ending":{"ending":"decoded"}}),
    )
  end

  it "reads every event back" do
    events = [
      AdapterEvent.started("PUT", "/v1/embed"),
      AdapterEvent.response(201),
      AdapterEvent.transport_eof(2, 5),
      AdapterEvent.corrupt(9),
      AdapterEvent.identity_exhausted,
      AdapterEvent.finished(AdapterEnding.dropped),
      AdapterEvent.provider(AdapterVerdict.new(finish_reason: "stop"), "resp-1"),
      AdapterEvent.usage(AdapterUsage.new(input_tokens: 3_u64)),
      AdapterEvent.error_envelope("rate_limited", "429", "slow down"),
    ]

    events.each do |event|
      restored = AdapterEvent.from_json(event.to_json)
      restored.kind.should eq(event.kind)
      restored.to_json.should eq(event.to_json)
    end
  end

  it "refuses an event tag it does not know" do
    expect_raises(Exception) do
      AdapterEvent.from_json(%({"event":"teleported"}))
    end
  end
end

describe "an adapter ending's wire form" do
  it "writes each ending under its own tag" do
    AdapterEnding.decoded.to_json.should eq(%({"ending":"decoded"}))
    AdapterEnding.terminal.to_json.should eq(%({"ending":"terminal"}))
    AdapterEnding.dropped.to_json.should eq(%({"ending":"dropped"}))
    AdapterEnding.eof(4).to_json.should eq(%({"ending":"eof","after":4}))
    AdapterEnding.partial_frame(12, 4).to_json.should eq(
      %({"ending":"partial_frame","byte_count":12,"after":4}),
    )
  end

  it "writes a failure with its boundary, kind, status and retry verdict" do
    ending = AdapterEnding.error(
      boundary: AdapterErrorBoundary::Request,
      kind: "request",
      status: 400,
      retryable: false,
    )

    ending.to_json.should eq(
      %({"ending":"error","boundary":"request","kind":"request",) +
      %("status":400,"retryable":false}),
    )
    # The status is written even when the failure carried none.
    AdapterEnding.error(
      boundary: AdapterErrorBoundary::Transport,
      kind: "http",
      retryable: true,
    ).to_json.should eq(
      %({"ending":"error","boundary":"transport","kind":"http",) +
      %("status":null,"retryable":true}),
    )
  end

  it "reads every ending back" do
    endings = [
      AdapterEnding.decoded,
      AdapterEnding.terminal,
      AdapterEnding.dropped,
      AdapterEnding.eof(4),
      AdapterEnding.partial_frame(12, 4),
      AdapterEnding.error(boundary: AdapterErrorBoundary::ProviderResponse, kind: "provider_response", status: 503, retryable: true),
    ]

    endings.each do |ending|
      AdapterEnding.from_json(ending.to_json).to_json.should eq(ending.to_json)
    end
  end
end

describe "an adapter observation" do
  it "writes the correlation beside the event, with no runtime handle" do
    observation = AdapterObservation.new(
      operation: "chat-1",
      attempt: 2_u64,
      host_attempt: 3_u64,
      event: AdapterEvent.started("POST", "/v1/chat/completions"),
    )

    observation.to_json.should eq(
      %({"operation":"chat-1","attempt":2,"host_attempt":3,) +
      %("event":{"event":"started","method":"POST","route":"/v1/chat/completions"}}),
    )
    # An attempt whose identity is exhausted names no ordinal, and the host
    # ordinal is absent unless the host supplied one.
    AdapterObservation.new(
      operation: "chat-1",
      event: AdapterEvent.identity_exhausted,
    ).to_json.should eq(%({"operation":"chat-1","event":{"event":"identity_exhausted"}}))
  end

  it "carries analysis-only metadata apart from the event" do
    observation = AdapterObservation.new(
      operation: "chat-1",
      attempt: 1_u64,
      event: AdapterEvent.response(200),
      analysis: AdapterAnalysis.new(
        response_id: "resp-9",
        headers: {"x-request-id" => "req-9"},
      ),
    )

    observation.to_json.should eq(
      %({"operation":"chat-1","attempt":1,"event":{"event":"response","status":200},) +
      %("analysis":{"response_id":"resp-9",) +
      %("headers":{"x-request-id":"req-9"}}}),
    )

    # Both analysis fields are written; null says the transport stated nothing,
    # which is not the same as an empty header map.
    AdapterAnalysis.new(headers: {} of String => String).to_json.should eq(
      %({"response_id":null,"headers":{}}),
    )
    AdapterAnalysis.new.to_json.should eq(%({"response_id":null,"headers":null}))
  end

  it "round-trips through the action and back" do
    observation = AdapterObservation.new(
      operation: "chat-1",
      attempt: 1_u64,
      event: AdapterEvent.finished(AdapterEnding.terminal),
      analysis: AdapterAnalysis.new(response_id: "resp-9"),
    )

    action = Action.adapter(observation)
    action.kind.adapter?.should be_true
    restored = Action.from_json(action.to_json).adapter
    restored.should_not be_nil
    restored.as(AdapterObservation).operation.should eq("chat-1")
    restored.as(AdapterObservation).analysis.try(&.response_id).should eq("resp-9")
  end
end

describe "an adapter fact inside a trace" do
  it "compares on semantics, ignoring the analysis" do
    # Upstream's comparison strips a provider-boundary observation's analysis:
    # volatile diagnostics are not semantics, and the correlation is.
    base = AdapterObservation.new(
      operation: "chat-1",
      attempt: 1_u64,
      event: AdapterEvent.response(200),
      analysis: AdapterAnalysis.new(response_id: "resp-9"),
    )
    other = AdapterObservation.new(
      operation: "chat-1",
      attempt: 1_u64,
      event: AdapterEvent.response(200),
      analysis: AdapterAnalysis.new(response_id: "resp-other"),
    )

    logged = ObservationLog.new
    logged.observe(
      Observation.new(
        Subject.scoped("run-1"),
        Stage::Handler,
        Emitter.named("rig-core/adapter"),
        Action.adapter(base),
      ),
    )
    compared = ObservationLog.new
    compared.observe(
      Observation.new(
        Subject.scoped("run-1"),
        Stage::Handler,
        Emitter.named("rig-core/adapter"),
        Action.adapter(other),
      ),
    )

    Crig::Observe.compare(logged.trace, compared.trace)
      .should be_a(Crig::Observe::Comparison::Equal)

    # A different attempt ordinal is a different fact.
    diverging = AdapterObservation.new(
      operation: "chat-1",
      attempt: 2_u64,
      event: AdapterEvent.response(200),
    )
    third = ObservationLog.new
    third.observe(
      Observation.new(
        Subject.scoped("run-1"),
        Stage::Handler,
        Emitter.named("rig-core/adapter"),
        Action.adapter(diverging),
      ),
    )
    Crig::Observe.compare(logged.trace, third.trace)
      .should be_a(Crig::Observe::Comparison::Diverged)
  end
end
