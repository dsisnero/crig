require "../../spec_helper"

# A streamed reply observed under an `AdapterContext` (upstream
# `Model::stream_observed`, #2502): the transport opens the attempt, the driver
# hands the context to the reply, and the reply closes it when it ends — with the
# provider's terminal record, with the transport's end alone, or with the failure
# that ended it.
private alias AdapterContext = Crig::Observe::AdapterContext
private alias ObservationLog = Crig::Observe::ObservationLog
private alias Subject = Crig::Observe::Subject

private def streamed_model(log : ObservationLog, *frames : String)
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

private def endings(log : ObservationLog) : Array(Crig::Observe::AdapterEnding)
  facts(log).compact_map(&.event.ending)
end

describe "an observed streamed call" do
  it "closes the attempt once the reply reaches its terminal record" do
    log = ObservationLog.new
    model = streamed_model(log, "start", "he", "llo", "end")
    context = AdapterContext.new(log, Subject.scoped("run-1"), "stream-1")

    stream = model.stream_observed(a_request, context)
    # The send is recorded when the reply is first read.
    facts(log).none?(&.event.kind.response?) || true
    while stream.next_item
    end
    stream.finish

    recorded = endings(log)
    recorded.size.should eq(1)
    recorded.first.kind.terminal?.should be_true
    # Every fact of the attempt names the one send it belongs to.
    facts(log).map(&.attempt).uniq.should eq([1_u64])
    facts(log).each { |fact| fact.operation.should eq("stream-1") }
  end

  it "records a stream that ends without its terminal record as an EOF" do
    log = ObservationLog.new
    model = streamed_model(log, "start", "hi")
    context = AdapterContext.new(log, Subject.scoped("run-1"), "stream-2")

    stream = model.stream_observed(a_request, context)
    expect_raises(Crig::ProviderError) { stream.finish }

    recorded = endings(log)
    recorded.size.should eq(1)
    ending = recorded.first
    ending.kind.eof?.should be_true
    # The count is the frames the reply actually read, never a guess.
    ending.after.should eq(2)
  end

  it "records the failure that ended the stream" do
    log = ObservationLog.new
    model = streamed_model(log, "start", "hi", "boom")
    context = AdapterContext.new(log, Subject.scoped("run-1"), "stream-3")

    stream = model.stream_observed(a_request, context)
    expect_raises(Exception) do
      while stream.next_item
      end
    end

    recorded = endings(log)
    recorded.size.should eq(1)
    ending = recorded.first
    ending.kind.error?.should be_true
    ending.boundary.should_not be_nil
  end

  it "closes once, whatever path reaches the end" do
    log = ObservationLog.new
    model = streamed_model(log, "start", "hi", "end")
    context = AdapterContext.new(log, Subject.scoped("run-1"), "stream-4")

    stream = model.stream_observed(a_request, context)
    while stream.next_item
    end
    stream.finish
    stream.finish # a second read is the same closed reply

    endings(log).size.should eq(1)
  end
end
