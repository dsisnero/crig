require "../../spec_helper"

# A call observed under an `AdapterContext` (upstream `Model::call_observed`,
# #2502): the exchange carries the context, the observing transport records the
# attempt, and the driver closes it — so a trace sees `started`, `response` and
# one `finished`, in order, under the operation's name.
private alias AdapterContext = Crig::Observe::AdapterContext
private alias AdapterEnding = Crig::Observe::AdapterEnding
private alias ObservationLog = Crig::Observe::ObservationLog
private alias Subject = Crig::Observe::Subject

private def observed_model(log : ObservationLog, *frames : String)
  Crig::Driver::Model.new(
    CompletionSpecWire.new,
    Crig::Observe::ObservingTransport.new(WireSpecStreamTransport.new(stream_frames(*frames))),
  )
end

private def a_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
end

private def facts(log : ObservationLog) : Array(Crig::Observe::AdapterObservation)
  log.trace.observations.map do |observation|
    action = observation.action
    raise "not an adapter fact" unless action.kind.adapter?

    action.adapter.as(Crig::Observe::AdapterObservation)
  end
end

describe "an observed call" do
  it "records the attempt the exchange named, and closes it once" do
    log = ObservationLog.new
    model = observed_model(log, "start", "hello", "end")
    context = AdapterContext.new(log, Subject.scoped("run-1"), "call-1")

    response = model.call_observed(a_request, context)
    response.provider.should eq("completion-spec")

    recorded = facts(log)
    # `started` and `response` come from the observing transport, the fold's
    # provider facts from its projector, and the ending from the driver.
    recorded.first.event.kind.started?.should be_true
    recorded.map(&.attempt).uniq.should eq([1_u64])

    endings = recorded.compact_map(&.event.ending)
    endings.size.should eq(1)
    endings.first.kind.decoded?.should be_true

    # Nothing names the operation's secret or a runtime handle.
    recorded.each { |fact| fact.operation.should eq("call-1") }
  end

  it "records a failed call as an error ending, with the boundary it failed at" do
    log = ObservationLog.new
    model = Crig::Driver::Model.new(
      CompletionSpecWire.new,
      Crig::Observe::ObservingTransport.new(
        WireSpecFailingTransport.new(Crig::ProviderError.provider("provider down")),
      ),
    )
    context = AdapterContext.new(log, Subject.scoped("run-1"), "call-2")

    expect_raises(Crig::ProviderError) do
      model.call_observed(a_request, context)
    end

    endings = facts(log).compact_map(&.event.ending)
    endings.size.should eq(1)
    ending = endings.first
    ending.kind.error?.should be_true
    ending.boundary.should_not be_nil
    ending.error_kind.should_not be_nil
  end

  it "observes the same facts through an erased handle" do
    log = ObservationLog.new
    erased = observed_model(log, "start", "hello", "end").erase
    context = AdapterContext.new(log, Subject.scoped("run-1"), "call-3")

    erased.call_observed(a_request, context).provider.should eq("completion-spec")

    recorded = facts(log)
    recorded.first.event.kind.started?.should be_true
    recorded.compact_map(&.event.ending).size.should eq(1)
    recorded.each { |fact| fact.operation.should eq("call-3") }
  end

  it "records nothing when no context is handed to the call" do
    log = ObservationLog.new
    context = AdapterContext.new(log, Subject.scoped("run-1"), "unused")

    observed_model(log, "start", "hello", "end").call(a_request)
    context.begin("POST", "/unused").as(Crig::Observe::AdapterAttempt).abandon

    facts(log).size.should eq(2) # only the explicitly begun attempt
    facts(log).compact_map(&.event.ending).size.should eq(1)
  end
end
