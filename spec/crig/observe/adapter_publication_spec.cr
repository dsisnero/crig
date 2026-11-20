require "../../spec_helper"

# Where an observed send's facts go (upstream `observe/adapter.rs`'s
# `AdapterSlot`, #2502): a send the exchange names a context for *publishes* each
# fact as it happens, so the observation log is the record; a send nobody observes
# is kept as a value instead. One send is never both.
private alias PubLog = Crig::Observe::ObservationLog
private alias PubContext = Crig::Observe::AdapterContext
private alias PubSubject = Crig::Observe::Subject
private alias PubFact = Crig::Observe::AdapterObservation
private alias PubAction = Crig::Observe::Action

# A chat reply, so the wire's projector has facts to read and the transport reports
# the status it arrived under.
private def pub_reply_body : Bytes
  (%({"id":"chatcmpl-1","object":"chat.completion","model":"gpt-4.1-nano",) +
    %("choices":[{"index":0,"message":{"role":"assistant","content":"pong"},) +
    %("finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}})).to_slice
end

private def pub_transport(client : HttpTransportSpecClient)
  Crig::Observe::ObservingTransport.new(Crig::Driver::HttpTransport.new(client))
end

private def pub_model(client : HttpTransportSpecClient)
  Crig::Driver::Model.new(
    chat_wire_config.chat("gpt-4.1-nano"),
    pub_transport(client),
  )
end

private def pub_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
end

private def pub_facts(log : PubLog) : Array(PubFact)
  log.trace.observations.map do |observation|
    action = observation.action
    raise "not an adapter fact" unless action.kind.adapter?

    action.adapter.as(PubFact)
  end
end

describe "an observed send's publication" do
  # The log is the record: every fact the send states, in the order it stated it,
  # under the operation the context was witnessed with and one attempt.
  it "publishes every fact, in order, under one operation" do
    log = PubLog.new
    context = PubContext.new(log, PubSubject.scoped("run-1"), "call-1")

    pub_model(HttpTransportSpecClient.new(body: pub_reply_body)).call_observed(pub_request, context)

    facts = pub_facts(log)
    # What this wire states, in the order it states it: the send started, the
    # status it arrived under, the usage and verdict its projector read, and the
    # attempt closing. (A streamed reply adds its transport ending here.)
    facts.map(&.event.kind.to_s.underscore).should eq([
      "started", "response", "usage", "provider", "finished",
    ])
    facts.map(&.operation).uniq.should eq(["call-1"])
    facts.map(&.attempt).uniq.should eq([1_u64])
    facts.compact_map(&.event.ending).size.should eq(1)
  end

  # The transport no longer keeps a second record of a send the log already holds:
  # the two would drift.
  it "keeps no value record for a send it published" do
    log = PubLog.new
    transport = pub_transport(HttpTransportSpecClient.new(body: pub_reply_body))
    context = PubContext.new(log, PubSubject.scoped("run-1"), "call-1")

    Crig::Driver::Model.new(chat_wire_config.chat("gpt-4.1-nano"), transport)
      .call_observed(pub_request, context)

    pub_facts(log).should_not be_empty
    transport.attempts.should be_empty
  end

  # A send nobody observes has no log to publish into, so it stays a value: the
  # division of labour is the exchange's context, not a flag.
  it "keeps a value for a send nobody observes" do
    log = PubLog.new
    transport = pub_transport(HttpTransportSpecClient.new(body: pub_reply_body))

    Crig::Driver::Model.new(chat_wire_config.chat("gpt-4.1-nano"), transport).call(pub_request)

    transport.attempts.size.should eq(1)
    transport.attempts.first.status.should eq(200)
    log.empty?.should be_true
  end
end

describe "the adapter action's wire form" do
  # A published fact is data: a trace that holds one can be stored and read back.
  it "round-trips a provider-boundary fact" do
    log = PubLog.new
    context = PubContext.new(log, PubSubject.scoped("run-1"), "call-1")
    pub_model(HttpTransportSpecClient.new(body: pub_reply_body)).call_observed(pub_request, context)

    fact = pub_facts(log).first
    action = PubAction.adapter(fact)

    action.to_wire.should eq("adapter")
    PubAction.from_json(action.to_json).to_json.should eq(action.to_json)
    PubAction.from_json(action.to_json).adapter.try(&.operation).should eq("call-1")
  end
end
