require "../../../spec_helper"

# Hyperbolic is an OpenAI client on the HYPERBOLIC dialect upstream
# (`providers/hyperbolic.rs`'s `openai_vendor!` and `client/openai.rs`). The
# dialect carries the differences: the routes live under `/v1` on the bare
# host, images name the model with `model_name` and answer in an `images`
# envelope, and speech is addressed by *language* rather than by model, with
# the audio base64-encoded inside a JSON reply.
private def with_hyperbolic_media_reply(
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
  client = Crig::Providers::Hyperbolic::Client.new("hyperbolic-key", "http://127.0.0.1:#{address.port}")
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "Hyperbolic client media factories" do
  it "generates an image with the dialect's model_name body and images envelope" do
    encoded = Base64.strict_encode("png-bytes")
    with_hyperbolic_media_reply(%({"images":[{"image":"#{encoded}"}]})) do |client, requests, bodies|
      model = client.image_generation(Crig::Providers::Hyperbolic::SDXL_TURBO)
      model.name.should eq("hyperbolic")
      model.id.should eq("SDXL-turbo")
      response = nil
      with_span_capture do
        response = model.call(Crig::ImageGenerationRequest.new("a red circle", 256, 512))
      end
      reply = response.as(Crig::ImageGenerationResponse)
      reply.image.should eq("png-bytes".to_slice)

      posted = requests.first
      posted.resource.should eq("/v1/image/generation")
      posted.headers["Authorization"].should eq("Bearer hyperbolic-key")
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"model_name":"SDXL-turbo","prompt":"a red circle","height":512,"width":256})),
      )
    end
  end

  it "speaks through the language-addressed route and decodes the envelope" do
    encoded = Base64.strict_encode("audio-bytes")
    with_hyperbolic_media_reply(%({"audio":"#{encoded}"})) do |client, requests, bodies|
      # This endpoint is addressed by language: the identifier IS the model.
      model = client.audio_generation("EN")
      model.name.should eq("hyperbolic")
      model.id.should eq("EN")
      response = model.call(Crig::AudioGenerationRequest.new("hello", "narrator", 1.25_f32))
      reply = response.as(Crig::AudioGenerationResponse)
      reply.audio.should eq("audio-bytes".to_slice)
      reply.provider.should eq("hyperbolic")

      posted = requests.first
      posted.resource.should eq("/v1/audio/generation")
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"language":"EN","speaker":"narrator","text":"hello","speed":1.25})),
      )
    end
  end

  it "preserves the rejected reply on the unified error" do
    body = %({"error":"boom"})
    with_hyperbolic_media_reply(body, status: 502) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.audio_generation("EN").call(Crig::AudioGenerationRequest.new("hello", "", 1.0_f32))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(502)
      error.provider_response_body.should eq(body)
      requests.size.should eq(1)
    end
  end
end

# The builder adapters that satisfy `ImageGenerationClient`/`AudioGenerationClient`
# stay until Phase 11 retires the legacy traits, but they execute through the
# same factories, so they report Hyperbolic and hit the same routes.
describe Crig::Providers::Hyperbolic::ImageGenerationModel do
  it "builds the request through the dialect's wire" do
    encoded = Base64.strict_encode("png-bytes")
    with_hyperbolic_media_reply(%({"images":[{"image":"#{encoded}"}]})) do |client, requests, _bodies|
      response = client.image_generation_model(Crig::Providers::Hyperbolic::SDXL_TURBO)
        .image_generation_request
        .prompt("a red circle")
        .width(256)
        .height(512)
        .send

      response.image.should eq("png-bytes".to_slice)
      response.provider.should eq("hyperbolic")
      requests.first.resource.should eq("/v1/image/generation")
    end
  end
end

describe Crig::Providers::Hyperbolic::AudioGenerationModel do
  it "builds the request through the dialect's wire" do
    encoded = Base64.strict_encode("audio-bytes")
    with_hyperbolic_media_reply(%({"audio":"#{encoded}"})) do |client, requests, bodies|
      response = client.audio_generation_model("EN")
        .audio_generation_request
        .text("hello")
        .voice("narrator")
        .send

      response.audio.should eq("audio-bytes".to_slice)
      response.provider.should eq("hyperbolic")
      requests.first.resource.should eq("/v1/audio/generation")
      JSON.parse(bodies.first)["language"].as_s.should eq("EN")
    end
  end
end
