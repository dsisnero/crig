require "../../../../spec_helper"

# The Interactions wires (upstream `interactions_api::{Interactions,
# InteractionResume}`, #2538): what each mode sends — the path, the framing, the
# credential's carrier, and the query — and the span names the family records.
private alias Interactions = Crig::Providers::Gemini::Interactions

private def interactions_config : Crig::Providers::Gemini::GeminiConfig
  Crig::Providers::Gemini::GeminiConfig.new("test-key")
end

private def interactions_probe : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("probe")],
  )
end

describe Interactions::Wire::Interactions do
  it "lets the mode choose the query and the framing, with the key in a header" do
    wire = interactions_config.interactions("gemini-2.5-flash")

    unary = wire.encode(interactions_probe, Crig::Wire::Mode::Unary)
    unary.request.path.should eq("/v1beta/interactions")
    unary.request.query.should be_nil
    unary.framing.whole?.should be_true
    # This family authenticates by header, so no credential is in the URI.
    unary.request.headers["x-goog-api-key"].should eq("test-key")

    streaming = wire.encode(interactions_probe, Crig::Wire::Mode::Streaming)
    streaming.request.query.should eq("alt=sse")
    streaming.framing.sse?.should be_true
    # Gemini supplies no transport request-id response header.
    streaming.request_id_header.should be_nil

    # `stream` rides the body on this wire as well as the query.
    body = JSON.parse(String.new(streaming.body.bytes.not_nil!))
    body["stream"].should eq(JSON.parse("true"))
  end

  it "keeps the span names this wire has always recorded" do
    descriptor = interactions_config.interactions("gemini-2.5-flash").describe
    telemetry = descriptor.telemetry.not_nil!

    telemetry.call(Crig::Wire::Mode::Unary)
      .should eq(Crig::Telemetry::GenAiOperation::Interactions)
    telemetry.call(Crig::Wire::Mode::Streaming)
      .should eq(Crig::Telemetry::GenAiOperation::InteractionsStreaming)
    descriptor.model.should eq("gemini-2.5-flash")
    descriptor.name.should eq("gcp.gemini")
  end
end

describe Interactions::Wire::InteractionResume do
  it "polls one interaction unary and resumes it streamed" do
    poll = interactions_config.interaction("v1_REDACTED_1")
      .encode(interactions_probe, Crig::Wire::Mode::Unary)
    poll.request.method.should eq("GET")
    poll.request.path.should eq("/v1beta/interactions/v1_REDACTED_1")
    poll.request.query.should be_nil
    poll.framing.whole?.should be_true
    poll.request.headers["x-goog-api-key"].should eq("test-key")

    resumed = interactions_config.interaction_resumed("v1_REDACTED_1", "42")
      .encode(interactions_probe, Crig::Wire::Mode::Streaming)
    resumed.request.method.should eq("GET")
    resumed.request.path.should eq("/v1beta/interactions/v1_REDACTED_1")
    resumed.request.query.should eq("stream=true&last_event_id=42&alt=sse")
    resumed.framing.sse?.should be_true

    # Resuming without a cursor asks for the stream from its beginning, which
    # is the API's own default.
    from_start = interactions_config.interaction_resumed("v1_REDACTED_1")
      .encode(interactions_probe, Crig::Wire::Mode::Streaming)
    from_start.request.query.should eq("stream=true&alt=sse")
  end

  it "addresses no model, because the interaction names its own" do
    descriptor = interactions_config.interaction("v1_REDACTED_1").describe

    descriptor.model.should be_nil
    descriptor.telemetry.not_nil!.call(Crig::Wire::Mode::Unary)
      .should eq(Crig::Telemetry::GenAiOperation::Interactions)
  end

  it "ignores the request it is given" do
    wire = interactions_config.interaction("v1_REDACTED_1")
    empty = Crig::Completion::Request::CompletionRequest.new(chat_history: [] of Crig::Completion::Message)

    wire.encode(empty, Crig::Wire::Mode::Unary).request.path
      .should eq(wire.encode(interactions_probe, Crig::Wire::Mode::Unary).request.path)
  end
end

describe "Gemini's Interactions doors" do
  it "builds the wires from a client on its own transport" do
    client = Crig::Providers::Gemini::Client.new("test-key", "https://example.test")

    client.config.interactions("gemini-2.5-flash").describe.model.should eq("gemini-2.5-flash")
    client.config.interaction("v1_1").interaction_id.should eq("v1_1")
    client.config.interaction_resumed("v1_1", "42").last_event_id.should eq("42")
    client.config.interaction_resumed("v1_1").last_event_id.should be_nil

    # The doors hand back models, so a caller drives the wire the v0.43 way.
    client.interactions("gemini-2.5-flash").should_not be_nil
    client.interaction("v1_1").should_not be_nil
    client.interaction_resumed("v1_1", "42").should_not be_nil
  end
end
