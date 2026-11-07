require "../../../../spec_helper"

# The Chat Completions observation projector (upstream
# `openai::wire::chat::ChatDecoder::project`, #2502): a reply's or chunk's
# usage, verdict, model, response id and error envelope, read before
# normalization discards them, with every forwarded string scrubbed.
private alias ChatProjection = Crig::Providers::OpenAI::Wire::Chat::Projection
private alias ObserveAttempt = Crig::Observe::AttemptObservation
private alias ObserveSink = Crig::Observe::ObservationSink

private def chat_projection_attempt(secrets : Array(String) = [] of String) : ObserveAttempt
  ObserveAttempt.new("POST", "/v1/chat/completions", secrets)
end

private def project(payload : String, attempt : ObserveAttempt) : Nil
  ChatProjection.project(payload.to_slice, attempt.sink)
end

private def usage_of(attempt : ObserveAttempt) : Crig::Observe::AdapterUsage
  attempt.events.find(&.kind.usage?).not_nil!.usage.not_nil!
end

private def provider_events(attempt : ObserveAttempt) : Array(Crig::Observe::AdapterEvent)
  attempt.events.select(&.kind.provider?)
end

describe Crig::Providers::OpenAI::Wire::Chat::Projection do
  it "projects a unary reply's usage, verdict, model and response id" do
    attempt = chat_projection_attempt
    project(%({
      "id": "chatcmpl-1",
      "model": "gpt-4.1-nano",
      "usage": {
        "prompt_tokens": 11,
        "completion_tokens": 7,
        "total_tokens": 18,
        "prompt_tokens_details": {"cached_tokens": 3},
        "completion_tokens_details": {"reasoning_tokens": 2}
      },
      "choices": [{"finish_reason": "stop"}]
    }), attempt)

    usage = usage_of(attempt)
    usage.input_tokens.should eq(11)
    usage.output_tokens.should eq(7)
    usage.total_tokens.should eq(18)
    usage.cached_input_tokens.should eq(3)
    usage.reasoning_tokens.should eq(2)

    verdict = provider_events(attempt).first
    verdict.verdict.not_nil!.finish_reason.should eq("stop")
    verdict.verdict.not_nil!.model.should eq("gpt-4.1-nano")
    verdict.response_id.should eq("chatcmpl-1")
  end

  it "does not manufacture a verdict from a delta that carries no finish reason" do
    attempt = chat_projection_attempt

    project(%({"id":"chatcmpl-1","model":"gpt-4.1-nano","choices":[{"delta":{"content":"hi"}}]}), attempt)
    provider_events(attempt).should be_empty

    project(%({"id":"chatcmpl-1","model":"gpt-4.1-nano","choices":[{"finish_reason":"length"}]}), attempt)
    verdict = provider_events(attempt).first
    verdict.verdict.not_nil!.finish_reason.should eq("length")
    # The id the delta named rides on the terminal verdict.
    verdict.response_id.should eq("chatcmpl-1")
  end

  it "projects an in-band error envelope" do
    attempt = chat_projection_attempt
    project(%({
      "error": {"code": "rate_limit", "type": "requests", "message": "slow down"}
    }), attempt)

    envelope = attempt.events.find(&.kind.error_envelope?).not_nil!
    envelope.code.should eq("rate_limit")
    envelope.status.should eq("requests")
    envelope.message.should eq("slow down")
  end

  it "keeps a numeric error code and marks an unmodeled one invalid" do
    numeric = chat_projection_attempt
    project(%({"error":{"code":429,"message":"slow"}}), numeric)
    numeric.events.find(&.kind.error_envelope?).not_nil!.code.should eq("429")

    unmodeled = chat_projection_attempt
    project(%({"error":{"code":{"nested":true}}}), unmodeled)
    unmodeled.events.find(&.kind.error_envelope?).not_nil!.code.should eq("[invalid]")
  end

  it "scrubs the text it forwards" do
    attempt = chat_projection_attempt(["secret-token"])
    project(%({
      "id": "secret-token",
      "model": "secret-token",
      "choices": [{"finish_reason": "secret-token"}]
    }), attempt)

    verdict = provider_events(attempt).first
    verdict.response_id.should eq("[redacted]")
    verdict.verdict.not_nil!.model.should eq("[redacted]")
    verdict.verdict.not_nil!.finish_reason.should eq("[redacted]")
  end

  it "treats a null usage or details as absent" do
    attempt = chat_projection_attempt
    project(%({"usage":null,"choices":[]}), attempt)
    project(%({"usage":{"prompt_tokens":1,"prompt_tokens_details":null},"choices":[]}), attempt)

    usages = attempt.events.select(&.kind.usage?)
    usages.size.should eq(1)
    usages.first.usage.not_nil!.input_tokens.should eq(1)
    usages.first.usage.not_nil!.cached_input_tokens.should be_nil
  end

  it "projects nothing from a payload that is not JSON" do
    attempt = chat_projection_attempt
    project("[DONE]", attempt)
    project(%({"half":), attempt)

    attempt.events.should be_empty
  end

  it "reads a usage counter only when it is a non-negative number" do
    Crig::Observe.lenient_count(JSON.parse("11")).should eq(11_i64)
    Crig::Observe.lenient_count(JSON.parse(%("11"))).should be_nil
    Crig::Observe.lenient_count(JSON.parse("11.5")).should be_nil
    Crig::Observe.lenient_count(JSON.parse("-1")).should be_nil
    Crig::Observe.lenient_count(JSON.parse("null")).should be_nil
    Crig::Observe.lenient_count(nil).should be_nil
  end

  it "is carried by the chat wire's encoded request" do
    wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
      provider: "openai",
      model: "gpt-4.1-nano",
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
    )

    encoded = wire.encode(request, Crig::Wire::Mode::Unary)
    encoded.projection.should_not be_nil
    encoded.route.should eq(wire.quirks.completion_path)
  end
end
