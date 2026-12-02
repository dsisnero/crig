require "../../../../support/cohere_native"

describe "Cohere native observation" do
  it "a_reply_projects_its_metadata" do
    usage = JSON.parse(%({"tokens":{"input_tokens":1706,"output_tokens":43,"reasoning_tokens":7},"billed_units":{"input_tokens":56,"output_tokens":20},"cached_tokens":112}))
    client = HttpTransportSpecClient.new(body: CohereNative.reply(usage: usage).to_json.to_slice)
    log = Crig::Observe::ObservationLog.new
    context = Crig::Observe::AdapterContext.new(log, Crig::Observe::Subject.new, "call")
    model = Crig::Driver::Model.new(CohereNative.wire, Crig::Observe::ObservingTransport.new(Crig::Driver::HttpTransport.new(client)))
    model.call_observed(CohereNative.request, context)
    events = log.trace.observations.compact_map { |observation| observation.action.adapter.try(&.event) }
    events.any? { |event| event.usage.try(&.input_tokens) == 1706 }.should be_true
    events.any? { |event| event.verdict.try(&.finish_reason) == "COMPLETE" }.should be_true
    events.any? { |event| event.route == "/v2/chat" }.should be_true
    log.trace.observations.any? { |observation| observation.action.adapter.try(&.analysis).try(&.response_id) == "resp_1" }.should be_true
  end

  it "projects streamed terminal usage and scrubs values without changing decode decisions" do
    attempt = Crig::Observe::AttemptObservation.new("POST", "/v2/chat", ["secret"])
    Crig::Providers::Cohere::Wire::ChatProjection.project(%({"type":"message-start","id":"secret-reply"}).to_slice, attempt.sink)
    Crig::Providers::Cohere::Wire::ChatProjection.project(%({"type":"message-end","delta":{"finish_reason":"COMPLETE","usage":{"tokens":{"input_tokens":10,"output_tokens":5},"cached_tokens":3}}}).to_slice, attempt.sink)
    attempt.events.any? { |event| event.usage.try(&.total_tokens) == 15 }.should be_true
    attempt.events.any? { |event| event.usage.try(&.cached_input_tokens) == 3 }.should be_true
    attempt.events.map(&.to_json).join.should_not contain("secret")
  end
end
