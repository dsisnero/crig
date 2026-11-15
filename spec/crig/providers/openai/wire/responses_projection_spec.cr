require "../../../../spec_helper"

# The Responses observation projector (upstream
# `responses_api::wire::project_payload`, #2502): a reply's or event's verdict,
# model, response id, usage and error envelope, read before normalization
# discards them. A stream event nests the response object; an `error` event
# carries its envelope itself.
private alias ResponsesProjection = Crig::Providers::OpenAI::ResponsesProjection
private alias ObserveAttempt = Crig::Observe::AttemptObservation

private def responses_projection_attempt(secrets : Array(String) = [] of String) : ObserveAttempt
  ObserveAttempt.new("POST", "/responses", secrets)
end

private def project_responses(payload : String, attempt : ObserveAttempt) : Nil
  ResponsesProjection.project(payload.to_slice, attempt.sink)
end

private def responses_usage(attempt : ObserveAttempt) : Crig::Observe::AdapterUsage
  attempt.events.find(&.kind.usage?).not_nil!.usage.not_nil!
end

private def responses_verdicts(attempt : ObserveAttempt) : Array(Crig::Observe::AdapterEvent)
  attempt.events.select(&.kind.provider?)
end

describe Crig::Providers::OpenAI::ResponsesProjection do
  it "projects a unary reply's usage, verdict, model and response id" do
    attempt = responses_projection_attempt
    project_responses(%({
      "id": "resp_1",
      "model": "gpt-4o",
      "status": "completed",
      "usage": {
        "input_tokens": 21,
        "output_tokens": 9,
        "total_tokens": 30,
        "input_tokens_details": {"cached_tokens": 4},
        "output_tokens_details": {"reasoning_tokens": 2}
      }
    }), attempt)

    usage = responses_usage(attempt)
    usage.input_tokens.should eq(21)
    usage.output_tokens.should eq(9)
    usage.total_tokens.should eq(30)
    usage.cached_input_tokens.should eq(4)
    usage.reasoning_tokens.should eq(2)

    verdict = responses_verdicts(attempt).first
    verdict.verdict.not_nil!.finish_reason.should eq("completed")
    verdict.verdict.not_nil!.model.should eq("gpt-4o")
    verdict.response_id.should eq("resp_1")
  end

  it "reads a stream event's nested response and leaves an in-progress status out" do
    attempt = responses_projection_attempt
    project_responses(%({
      "type": "response.created",
      "response": {
        "id": "resp_1",
        "model": "gpt-4o",
        "status": "in_progress",
        "usage": null
      }
    }), attempt)

    verdict = responses_verdicts(attempt).first
    verdict.verdict.not_nil!.finish_reason.should be_nil
    verdict.verdict.not_nil!.model.should eq("gpt-4o")
    verdict.response_id.should eq("resp_1")
    attempt.events.any?(&.kind.usage?).should be_false
  end

  it "reports an incomplete reason as the verdict detail" do
    attempt = responses_projection_attempt
    project_responses(%({
      "type": "response.incomplete",
      "response": {
        "id": "resp_1",
        "status": "incomplete",
        "incomplete_details": {"reason": "max_output_tokens"}
      }
    }), attempt)

    verdict = responses_verdicts(attempt).first
    verdict.verdict.not_nil!.finish_reason.should eq("incomplete")
    verdict.verdict.not_nil!.detail.should eq("max_output_tokens")
  end

  it "projects an error event's own fields" do
    attempt = responses_projection_attempt
    project_responses(%({
      "type": "error",
      "code": "rate_limit_exceeded",
      "message": "slow down"
    }), attempt)

    envelope = attempt.events.find(&.kind.error_envelope?).not_nil!
    envelope.code.should eq("rate_limit_exceeded")
    envelope.status.should be_nil
    envelope.message.should eq("slow down")
    # An error event is not a verdict.
    responses_verdicts(attempt).should be_empty
  end

  it "prefers an error event's nested envelope, which names its type" do
    attempt = responses_projection_attempt
    project_responses(%({
      "type": "error",
      "error": {"code": 429, "type": "requests", "message": "slow"}
    }), attempt)

    envelope = attempt.events.find(&.kind.error_envelope?).not_nil!
    envelope.code.should eq("429")
    envelope.status.should eq("requests")
    envelope.message.should eq("slow")
  end

  it "projects a failed response's verdict and its error envelope" do
    attempt = responses_projection_attempt
    project_responses(%({
      "type": "response.failed",
      "response": {
        "id": "resp_1",
        "status": "failed",
        "error": {"code": "server_error", "message": "boom"}
      }
    }), attempt)

    responses_verdicts(attempt).first.verdict.not_nil!.finish_reason.should eq("failed")
    envelope = attempt.events.find(&.kind.error_envelope?).not_nil!
    envelope.code.should eq("server_error")
    envelope.message.should eq("boom")
  end

  it "scrubs the text it forwards" do
    attempt = responses_projection_attempt(["secret-token"])
    project_responses(%({
      "id": "secret-token",
      "model": "secret-token",
      "status": "secret-token",
      "incomplete_details": {"reason": "secret-token"}
    }), attempt)

    verdict = responses_verdicts(attempt).first
    verdict.response_id.should eq("[redacted]")
    verdict.verdict.not_nil!.model.should eq("[redacted]")
    verdict.verdict.not_nil!.finish_reason.should eq("[redacted]")
    verdict.verdict.not_nil!.detail.should eq("[redacted]")
  end

  it "projects nothing from a payload that is not JSON" do
    attempt = responses_projection_attempt
    project_responses("data: [DONE]", attempt)
    project_responses(%({"half":), attempt)

    attempt.events.should be_empty
  end

  it "is carried by the Responses wire's encoded request" do
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(
      Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
      "test-key",
    ).responses("gpt-4o")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("say hi")],
    )

    encoded = wire.encode(request, Crig::Wire::Mode::Unary)
    encoded.projection.should_not be_nil
    encoded.route.should eq("/responses")
  end
end
