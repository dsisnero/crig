require "../../../spec_helper"

# xAI is an OpenAI client on the XAI dialect upstream
# (`providers/xai/mod.rs`'s `openai_vendor!` and `client/openai.rs`), so its
# speech and image factories bind the dialect's wires to the HTTP transport.
# The dialect is what makes the requests xAI's: `tts` takes no model at all,
# the image route takes `aspect_ratio` rather than `size`, and both stamp
# `x-request-id` on the way back.
private def with_xai_media_reply(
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
    context.response.headers["x-request-id"] = "xai-media-request"
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  client = Crig::Providers::XAI.new("xai-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "xAI client media factories" do
  it "speaks through the dialect's tts route, which takes no model" do
    with_xai_media_reply("audio-bytes", "application/octet-stream") do |client, requests, bodies|
      model = client.audio_generation(Crig::Providers::XAI::TTS_1)
      model.name.should eq("xai")
      model.id.should eq("tts-1")
      response = nil
      subscriber = with_span_capture do
        response = model.call(Crig::AudioGenerationRequest.new("hello", "", 1.0_f32))
      end
      reply = response.as(Crig::AudioGenerationResponse)
      reply.audio.should eq("audio-bytes".to_slice)
      reply.provider.should eq("xai")
      reply.provider_request_id.should eq("xai-media-request")
      # The reply is the audio itself, so there is no document to restate.
      reply.raw.raw.should be_nil
      subscriber.records.should contain({"audio_generation", "rig.provider_request_id", "xai-media-request"})

      posted = requests.first
      posted.resource.should eq("/v1/tts")
      posted.headers["Authorization"].should eq("Bearer xai-key")
      # The wire names no `Accept`: the dialect decides the reply shape.
      posted.headers["Accept"]?.should be_nil
      # xAI requires a voice when the caller leaves it empty, and takes no
      # model field at all (upstream `SpeechBody::Xai`).
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"text":"hello","voice_id":"eve","language":"en"})),
      )
    end
  end

  it "keeps the caller's voice when it names one" do
    with_xai_media_reply("audio-bytes", "application/octet-stream") do |client, _requests, bodies|
      client.audio_generation(Crig::Providers::XAI::TTS_1)
        .call(Crig::AudioGenerationRequest.new("hello", "orion", 1.0_f32))
      JSON.parse(bodies.first)["voice_id"].as_s.should eq("orion")
    end
  end

  it "generates an image through the dialect's body, which takes no size" do
    encoded = Base64.strict_encode("png-bytes")
    with_xai_media_reply(%({"data":[{"b64_json":"#{encoded}"}]})) do |client, requests, bodies|
      model = client.image_generation(Crig::Providers::XAI::GROK_IMAGINE_IMAGE)
      model.name.should eq("xai")
      model.id.should eq("grok-imagine-image")
      reply = model.call(Crig::ImageGenerationRequest.new("a red circle", 256, 512)).as(Crig::ImageGenerationResponse)
      reply.image.should eq("png-bytes".to_slice)

      posted = requests.first
      posted.resource.should eq("/v1/images/generations")
      # xAI takes no `size`; the aspect ratio and the base64 reply format are
      # the dialect's (`ImageBody::Xai`).
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"model":"grok-imagine-image","prompt":"a red circle","response_format":"b64_json","aspect_ratio":"1:1"})),
      )
    end
  end

  it "preserves the rejected reply on the unified error" do
    body = %({"error":"boom","code":"503"})
    with_xai_media_reply(body, status: 503) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.audio_generation(Crig::Providers::XAI::TTS_1)
          .call(Crig::AudioGenerationRequest.new("hello", "eve", 1.0_f32))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(body)
      error.provider_request_id.should eq("xai-media-request")
      requests.size.should eq(1)
    end
  end
end
