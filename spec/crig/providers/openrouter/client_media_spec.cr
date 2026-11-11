require "../../../spec_helper"

# OpenRouter is the OpenAI client on the OPENROUTER dialect upstream
# (`providers/openrouter/mod.rs`'s `openai_vendor!` and `client/openai.rs`):
# the three media factories bind the dialect's wires to the HTTP transport, so
# transcription takes the gateway's base64 `input_audio` body and speech the
# shared speech body, both carrying the client's app identity.
private def with_openrouter_media_reply(
  body : String,
  content_type : String = "application/json",
  status : Int32 = 200,
  &
)
  requests = [] of HTTP::Request
  bodies = [] of String
  server = HTTP::Server.new do |context|
    requests << context.request
    bodies << (context.request.body.try(&.gets_to_end) || "")
    context.response.status_code = status
    context.response.content_type = content_type
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  client = Crig::Providers::OpenRouter::Client.new(
    Crig::BearerAuth.new("sk-or-test"),
    "http://127.0.0.1:#{address.port}/api/v1",
    app_title: "crig",
    app_url: "https://crig.invalid",
    app_categories: ["cli-agent"],
  )
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "OpenRouter client media factories" do
  it "transcribes through the dialect's input_audio body, with the app identity" do
    body = %({"text":"gateway transcript","usage":{"type":"tokens","input_tokens":5,"output_tokens":2,"total_tokens":7}})
    with_openrouter_media_reply(body) do |client, requests, bodies|
      model = client.transcription(Crig::Providers::OpenRouter::WHISPER_1)
      model.name.should eq("openrouter")
      model.id.should eq("openai/whisper-1")
      response = nil
      subscriber = with_span_capture do
        response = model.call(
          Crig::TranscriptionRequest.new(Bytes[0x49_u8, 0x44_u8, 0x33_u8], "take.mp3", "en"),
        )
      end
      reply = response.as(Crig::TranscriptionResponse)
      reply.text.should eq("gateway transcript")
      reply.provider.should eq("openrouter")
      reply.usage.input_tokens.should eq(5)
      reply.usage.total_tokens.should eq(7)
      reply.raw.should eq(JSON.parse(body))
      # The OPENROUTER dialect names no request-id header, so the transport's
      # id is not invented.
      reply.provider_request_id.should be_nil
      subscriber.records.should contain({"transcription", "gen_ai.usage.input_tokens", "5"})

      posted = requests.first
      posted.resource.should eq("/api/v1/audio/transcriptions")
      posted.headers["Authorization"].should eq("Bearer sk-or-test")
      posted.headers["Content-Type"].should eq("application/json")
      # The client's app identity travels with the wire's request.
      posted.headers["X-OpenRouter-Title"].should eq("crig")
      posted.headers["HTTP-Referer"].should eq("https://crig.invalid")
      posted.headers["X-OpenRouter-Categories"].should eq("cli-agent")
      payload = JSON.parse(bodies.first)
      payload["model"].as_s.should eq("openai/whisper-1")
      payload["input_audio"]["data"].as_s.should eq(Base64.strict_encode(Bytes[0x49_u8, 0x44_u8, 0x33_u8]))
      payload["input_audio"]["format"].as_s.should eq("mp3")
      payload["language"].as_s.should eq("en")
    end
  end

  it "generates speech through the shared speech wire, without a response format" do
    with_openrouter_media_reply("\u0000\u00ffspeech", "application/octet-stream") do |client, requests, bodies|
      model = client.audio_generation(Crig::Providers::OpenRouter::KOKORO_82M)
      model.name.should eq("openrouter")
      model.id.should eq("hexgrad/kokoro-82m")
      response = nil
      subscriber = with_span_capture do
        response = model.call(Crig::AudioGenerationRequest.new("hi", "alloy", 1.25_f32))
      end
      reply = response.as(Crig::AudioGenerationResponse)
      reply.audio.should eq("\u0000\u00ffspeech".to_slice)
      reply.provider.should eq("openrouter")
      reply.raw.raw.should be_nil
      subscriber.spans.map { |(attributes, _)| attributes.metadata.name }.should contain("audio_generation")

      posted = requests.first
      posted.resource.should eq("/api/v1/audio/speech")
      posted.headers["Authorization"].should eq("Bearer sk-or-test")
      posted.headers["X-OpenRouter-Title"].should eq("crig")
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"model":"hexgrad/kokoro-82m","input":"hi","voice":"alloy","speed":1.25})),
      )
    end
  end

  it "preserves the gateway's rejected reply on the unified error" do
    body = %({"error":{"message":"gateway rate limited"}})
    with_openrouter_media_reply(body, status: 429) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription(Crig::Providers::OpenRouter::WHISPER_1)
          .call(Crig::TranscriptionRequest.new("abc".to_slice, "a.wav"))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(429)
      error.provider_response_body.should eq(body)
      error.retryable?.should be_true
      requests.size.should eq(1)
    end
  end
end
