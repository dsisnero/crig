require "../../../../spec_helper"

# The GenerateContent wire's own surface (upstream
# `providers/gemini/completion/tests.rs`): the endpoint and framing each mode
# picks, the credential's place in the query, the span names it keeps, and the
# one body builder it shares with the completion model.
private alias GeminiWire = Crig::Providers::Gemini::Wire::GenerateContent

describe GeminiWire do
  it "picks the endpoint, the framing and the key's place per mode" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash")

    unary = wire.encode(gemini_wire_request, Crig::Wire::Mode::Unary)
    unary_uri = URI.parse(unary.request.resource)
    unary_uri.path.should eq("/v1beta/models/gemini-2.5-flash:generateContent")
    # The key is a query parameter on this family, appended last.
    unary_uri.query.should eq("key=test-key")
    unary.framing.whole?.should be_true

    streaming = wire.encode(gemini_wire_request, Crig::Wire::Mode::Streaming)
    streaming_uri = URI.parse(streaming.request.resource)
    streaming_uri.path.should eq("/v1beta/models/gemini-2.5-flash:streamGenerateContent")
    # `alt=sse` is what makes the streamed reply an event stream rather than a
    # JSON array of the same chunks.
    streaming_uri.query.should eq("alt=sse&key=test-key")
    streaming.framing.sse?.should be_true
    # Gemini reports no transport request-id header.
    streaming.request_id_header.should be_nil
  end

  it "reports the pinned GenerateContent operation in both modes" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash")
    telemetry = wire.describe.telemetry.should_not be_nil

    telemetry.call(Crig::Wire::Mode::Unary)
      .should eq(Crig::Telemetry::GenAiOperation::GenerateContent)
    telemetry.call(Crig::Wire::Mode::Streaming)
      .should eq(Crig::Telemetry::GenAiOperation::GenerateContent)
    wire.describe.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    wire.describe.model.should eq("gemini-2.5-flash")
  end

  it "addresses the model the request names" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("probe")],
      model: "gemini-2.5-pro",
    )

    encoded = wire.encode(request, Crig::Wire::Mode::Unary)
    URI.parse(encoded.request.resource).path
      .should eq("/v1beta/models/gemini-2.5-pro:generateContent")
  end

  it "sends the request builder's body with the credential in the query" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash")
    encoded = wire.encode(gemini_wire_request("hello"), Crig::Wire::Mode::Unary)

    body = JSON.parse(String.new(encoded.body.bytes.not_nil!))
    body["contents"][0]["parts"][0]["text"].as_s.should eq("hello")
    # The key never rides the body, and the request's target carries it.
    String.new(encoded.body.bytes.not_nil!).should_not contain("test-key")
  end

  it "asks for SSE in the query of a streamed request only" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash")

    unary = wire.encode(gemini_wire_request, Crig::Wire::Mode::Unary)
    URI.parse(unary.request.resource).query.should eq("key=test-key")
    String.new(unary.body.bytes.not_nil!).should_not contain("alt=sse")
  end

  it "carries an explicit cache handle into the body" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key")
      .completion("gemini-2.5-flash")
      .with_cached_content("cachedContents/abc")

    body = JSON.parse(String.new(wire.encode(gemini_wire_request, Crig::Wire::Mode::Unary).body.bytes.not_nil!))
    body["cachedContent"].as_s.should eq("cachedContents/abc")
  end

  it "refuses a cached request that also sets a system instruction" do
    wire = Crig::Providers::Gemini::GeminiConfig.new("test-key")
      .completion("gemini-2.5-flash")
      .with_cached_content("cachedContents/abc")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("probe")],
      preamble: "be brief",
    )

    expect_raises(Crig::EncodeError, /cached content/) do
      wire.encode(request, Crig::Wire::Mode::Unary)
    end
  end

  it "reaches the same wire through the client's completion door" do
    client = Crig::Providers::Gemini::Client.new("test-key", "https://generativelanguage.googleapis.com")
    model = client.completion("gemini-2.5-flash")

    model.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    model.id.should eq("gemini-2.5-flash")
    encoded = model.wire.encode(gemini_wire_request, Crig::Wire::Mode::Unary)
    URI.parse(encoded.request.resource).path
      .should eq("/v1beta/models/gemini-2.5-flash:generateContent")
  end

  it "drops the signatures of finished turns and keeps the current turn's" do
    signed = ->(text : String) { Crig::Providers::Gemini::Part.text(text).with_thought_signature("sig-#{text}") }
    contents = [
      Crig::Providers::Gemini::Content.new([signed.call("done")], role: Crig::Providers::Gemini::Role::Model),
      Crig::Providers::Gemini::Content.new([Crig::Providers::Gemini::Part.text("next")], role: Crig::Providers::Gemini::Role::User),
      Crig::Providers::Gemini::Content.new([signed.call("live")], role: Crig::Providers::Gemini::Role::Model),
    ]

    Crig::Providers::Gemini.drop_finished_signatures(contents)

    # The turn before the newest user text is finished: its signature goes.
    contents[0].parts[0].thought_signature.should be_nil
    # Everything at or after the newest user text is the current turn, whose
    # signatures Gemini validates.
    contents[2].parts[0].thought_signature.should eq("sig-live")
  end
end
