require "../../../spec_helper"

# Venice is an OpenAI client on the VENICE dialect upstream
# (`providers/venice/mod.rs`'s `openai_vendor!` and `client/openai.rs`). Its
# base URL already carries `/api/v1` and the dialect moves only the image route
# (`/image/generate`, its own `width`/`height` body and bare-base64 `images`
# reply); transcription and speech stay the shared OpenAI bodies.
#
# Before this migration the client handed out an **OpenAI** transcription model
# built on an `OpenAI::Client`, so a Venice transcript reported `provider:
# "openai"` and used OpenAI's dialect. These cells pin the fix.
private def with_venice_media_reply(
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
  client = Crig::Providers::Venice::Client.new("venice-key", "http://127.0.0.1:#{address.port}/api/v1")
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "Venice client media factories" do
  it "transcribes on Venice's own dialect, not OpenAI's" do
    body = %({"text":"venice transcript","usage":{"type":"tokens","input_tokens":4,"output_tokens":2,"total_tokens":6}})
    with_venice_media_reply(body) do |client, requests, bodies|
      model = client.transcription(Crig::Providers::Venice::WHISPER_LARGE_V3)
      model.name.should eq("venice")
      model.id.should eq("openai/whisper-large-v3")
      reply = model.call(Crig::TranscriptionRequest.new("abc".to_slice, "clip.mp3", "en"))
        .as(Crig::TranscriptionResponse)
      reply.text.should eq("venice transcript")
      # The identity the old OpenAI-shaped adapter got wrong.
      reply.provider.should eq("venice")
      reply.usage.input_tokens.should eq(4)
      reply.raw.should eq(JSON.parse(body))

      posted = requests.first
      # The dialect's path is relative to the base that already carries
      # `/api/v1`.
      posted.resource.should eq("/api/v1/audio/transcriptions")
      posted.headers["Authorization"].should eq("Bearer venice-key")
      posted.headers["Content-Type"].should start_with("multipart/form-data;")
      bodies.first.should contain("openai/whisper-large-v3")
      bodies.first.should contain("clip.mp3")
    end
  end

  it "takes the model-free builder's request through the same wire" do
    with_venice_media_reply(%({"text":"builder transcript"})) do |client, requests, _bodies|
      request = Crig::TranscriptionRequestBuilder.new("abc".to_slice)
        .filename("clip.mp3")
        .language("en")
        .build
      reply = client.transcription(Crig::Providers::Venice::WHISPER_LARGE_V3).call(request)

      reply.text.should eq("builder transcript")
      reply.provider.should eq("venice")
      requests.first.resource.should eq("/api/v1/audio/transcriptions")
    end
  end

  it "generates an image through the dialect's own route and body" do
    encoded = Base64.strict_encode("png-bytes")
    with_venice_media_reply(%({"id":"generation-1","images":["#{encoded}"],"timing":{"inference_duration":12.5}})) do |client, requests, bodies|
      model = client.image_generation(Crig::Providers::Venice::VENICE_SD35)
      model.name.should eq("venice")
      model.id.should eq("venice-sd35")
      reply = model.call(Crig::ImageGenerationRequest.new("a red circle", 256, 512))
        .as(Crig::ImageGenerationResponse)
      # Venice sends the base64 payloads bare, with no `b64_json` wrapper.
      reply.image.should eq("png-bytes".to_slice)

      posted = requests.first
      posted.resource.should eq("/api/v1/image/generate")
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"model":"venice-sd35","prompt":"a red circle","width":256,"height":512})),
      )
    end
  end

  it "speaks through the shared speech body without inventing a voice" do
    with_venice_media_reply("audio-bytes", "application/octet-stream") do |client, requests, bodies|
      model = client.audio_generation(Crig::Providers::Venice::TTS_KOKORO)
      model.name.should eq("venice")
      reply = model.call(Crig::AudioGenerationRequest.new("hello", "", 1.0_f32))
        .as(Crig::AudioGenerationResponse)
      reply.audio.should eq("audio-bytes".to_slice)
      reply.provider.should eq("venice")

      posted = requests.first
      posted.resource.should eq("/api/v1/audio/speech")
      # Upstream's `SpeechBody::OpenAi` sends the caller's voice verbatim; the
      # v0.42 `af_sky` default was the port's own invention.
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"model":"tts-kokoro","input":"hello","voice":"","speed":1.0})),
      )
    end
  end

  it "preserves the rejected reply on the unified error" do
    body = %({"error":"Specified model not found: nope"})
    with_venice_media_reply(body, status: 404) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.image_generation(Crig::Providers::Venice::VENICE_SD35)
          .call(Crig::ImageGenerationRequest.new("circle", 256, 256))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(404)
      error.provider_response_body.should eq(body)
      requests.size.should eq(1)
    end
  end
end
