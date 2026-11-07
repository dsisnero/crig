require "../../../../spec_helper"

# The Anthropic Messages observation projector (upstream
# `MessagesDecoder::project`, #2502): the stop reason, model, message id,
# usage and error envelope, read off the unary reply and off the stream's
# `message_start`, `message_delta` and `error` events before normalization
# discards them.
private alias MessagesProjection = Crig::Providers::Anthropic::Wire::MessagesProjection
private alias ObserveAttempt = Crig::Observe::AttemptObservation
private alias ObserveSink = Crig::Observe::ObservationSink

private def messages_projection_attempt(secrets : Array(String) = [] of String) : ObserveAttempt
  ObserveAttempt.new("POST", "/v1/messages", secrets)
end

private def project_messages(payload : String, attempt : ObserveAttempt) : Nil
  MessagesProjection.project(payload.to_slice, attempt.sink)
end

private def messages_usage(attempt : ObserveAttempt) : Crig::Observe::AdapterUsage
  attempt.events.find(&.kind.usage?).not_nil!.usage.not_nil!
end

private def messages_verdicts(attempt : ObserveAttempt) : Array(Crig::Observe::AdapterEvent)
  attempt.events.select(&.kind.provider?)
end

describe Crig::Providers::Anthropic::Wire::MessagesProjection do
  it "projects a unary reply's usage, verdict, model and message id" do
    attempt = messages_projection_attempt
    project_messages(%({
      "id": "msg_1",
      "model": "claude-haiku-4-5-20251001",
      "stop_reason": "end_turn",
      "usage": {
        "input_tokens": 14,
        "output_tokens": 6,
        "cache_read_input_tokens": 2,
        "output_tokens_details": {"thinking_tokens": 3}
      }
    }), attempt)

    usage = messages_usage(attempt)
    usage.input_tokens.should eq(14)
    usage.output_tokens.should eq(6)
    usage.cached_input_tokens.should eq(2)
    usage.reasoning_tokens.should eq(3)
    # Anthropic reports no total; the projector never invents one.
    usage.total_tokens.should be_nil

    verdict = messages_verdicts(attempt).first
    verdict.verdict.not_nil!.finish_reason.should eq("end_turn")
    verdict.verdict.not_nil!.model.should eq("claude-haiku-4-5-20251001")
    verdict.response_id.should eq("msg_1")
  end

  it "reads the nested message_start and the terminal message_delta" do
    attempt = messages_projection_attempt

    project_messages(%({
      "type": "message_start",
      "message": {
        "id": "msg_1",
        "model": "claude-haiku-4-5",
        "usage": {"input_tokens": 14, "output_tokens": 1}
      }
    }), attempt)

    # `message_start` names the model, so it is a verdict already: the stop
    # reason is absent but the model and the id are not.
    started = messages_verdicts(attempt).first
    started.verdict.not_nil!.model.should eq("claude-haiku-4-5")
    started.verdict.not_nil!.finish_reason.should be_nil
    started.response_id.should eq("msg_1")
    messages_usage(attempt).input_tokens.should eq(14)

    project_messages(%({
      "type": "message_delta",
      "delta": {"stop_reason": "end_turn"},
      "usage": {"output_tokens": 6}
    }), attempt)

    finished = messages_verdicts(attempt).last
    finished.verdict.not_nil!.finish_reason.should eq("end_turn")
    # The id was reported with `message_start`, so the delta does not repeat
    # it.
    finished.response_id.should be_nil
    # Each report is its own snapshot; the later one replaces the earlier.
    attempt.events.select(&.kind.usage?).last.usage.not_nil!.output_tokens.should eq(6)
  end

  it "prefers the payload's own usage over the nested message's" do
    attempt = messages_projection_attempt
    project_messages(%({
      "usage": {"input_tokens": 20},
      "message": {"usage": {"input_tokens": 14}}
    }), attempt)

    messages_usage(attempt).input_tokens.should eq(20)
  end

  it "reports thinking tokens only when the usage report carries a details object" do
    with_details = messages_projection_attempt
    project_messages(%({"usage":{"output_tokens_details":{}}}), with_details)
    messages_usage(with_details).reasoning_tokens.should eq(0)

    without_details = messages_projection_attempt
    project_messages(%({"usage":{"input_tokens":1}}), without_details)
    messages_usage(without_details).reasoning_tokens.should be_nil
  end

  it "projects an in-band error envelope" do
    attempt = messages_projection_attempt
    project_messages(%({
      "type": "error",
      "error": {"type": "overloaded_error", "message": "Overloaded"}
    }), attempt)

    envelope = attempt.events.find(&.kind.error_envelope?).not_nil!
    envelope.code.should be_nil
    envelope.status.should eq("overloaded_error")
    envelope.message.should eq("Overloaded")
  end

  it "scrubs the text it forwards" do
    attempt = messages_projection_attempt(["secret-token"])
    project_messages(%({
      "id": "secret-token",
      "model": "secret-token",
      "stop_reason": "secret-token"
    }), attempt)

    verdict = messages_verdicts(attempt).first
    verdict.response_id.should eq("[redacted]")
    verdict.verdict.not_nil!.model.should eq("[redacted]")
    verdict.verdict.not_nil!.finish_reason.should eq("[redacted]")
  end

  it "treats a null usage or details as absent" do
    attempt = messages_projection_attempt
    project_messages(%({"usage":null}), attempt)
    project_messages(%({"usage":{"input_tokens":1,"output_tokens_details":null}}), attempt)

    usages = attempt.events.select(&.kind.usage?)
    usages.size.should eq(1)
    usages.first.usage.not_nil!.input_tokens.should eq(1)
    usages.first.usage.not_nil!.reasoning_tokens.should be_nil
  end

  it "projects nothing from a payload that is not JSON" do
    attempt = messages_projection_attempt
    project_messages("event: message_stop", attempt)
    project_messages(%({"half":), attempt)

    attempt.events.should be_empty
  end

  it "is carried by the Messages wire's encoded request" do
    wire = Crig::Providers::Anthropic::Wire::Messages.new(
      Crig::Providers::Anthropic::AnthropicConfig.new("sk-test"),
      "claude-haiku-4-5",
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
      max_tokens: 32,
    )

    encoded = wire.encode(request, Crig::Wire::Mode::Unary)
    encoded.projection.should_not be_nil
    encoded.route.should eq("/v1/messages")
  end
end
