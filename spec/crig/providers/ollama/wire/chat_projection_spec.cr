require "../../../../support/ollama_native"

describe "Ollama native observation" do
  it "projects usage, cached counts, verdict, model and scrubbed errors" do
    attempt = Crig::Observe::AttemptObservation.new("POST", "/api/chat", ["secret"])
    projection = Crig::Providers::Ollama::Wire::ChatProjection
    projection.project(OllamaNative.done.to_json.to_slice, attempt.sink)
    projection.project(%({"error":"out of memory"}).to_slice, attempt.sink)
    projection.project(%({"error":"secret"}).to_slice, attempt.sink)
    before = attempt.events.size
    projection.project("not json".to_slice, attempt.sink)
    attempt.events.size.should eq(before)
    attempt.events.any? { |event| event.usage.try(&.input_tokens) == 12 }.should be_true
    attempt.events.any? { |event| event.usage.try(&.total_tokens) == 19 }.should be_true
    attempt.events.any? { |event| event.usage.try(&.cached_input_tokens) == 4 }.should be_true
    attempt.events.any? { |event| event.verdict.try(&.finish_reason) == "stop" }.should be_true
    attempt.events.any? { |event| event.verdict.try(&.model) == OllamaNative::MODEL }.should be_true
    text = attempt.events.to_json
    text.should contain("out of memory")
    text.should_not contain("secret")
  end

  it "attaches the projection to actual native HTTP transport" do
    client = HttpTransportSpecClient.new(body: OllamaNative.whole.to_json.to_slice)
    log = Crig::Observe::ObservationLog.new
    context = Crig::Observe::AdapterContext.new(log, Crig::Observe::Subject.new, "call")
    model = Crig::Driver::Model.new(OllamaNative.wire, Crig::Observe::ObservingTransport.new(Crig::Driver::HttpTransport.new(client)))
    model.call_observed(OllamaNative.request, context)
    events = log.trace.observations.compact_map { |observation| observation.action.adapter.try(&.event) }
    events.any? { |event| event.route == "/api/chat" }.should be_true
    events.any? { |event| event.usage.try(&.cached_input_tokens) == 4 }.should be_true
  end
end
