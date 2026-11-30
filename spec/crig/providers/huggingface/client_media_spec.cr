require "../../../spec_helper"

# Hugging Face is an OpenAI client on the HUGGINGFACE dialect upstream
# (`providers/huggingface.rs`'s `openai_vendor!`). Two quirks shape its media:
# `model_is_modality_path` addresses the model as the endpoint's path, and the
# dialect's `ImageBody::HuggingFace` sends the router's own body and answers
# with the image bytes. Only the router's own inference backend serves them.
private def with_huggingface_media_reply(
  body : String,
  content_type : String = "application/json",
  status : Int32 = 200,
  subprovider : Crig::Providers::OpenAI::Wire::SubRoute = Crig::Providers::OpenAI::Wire::SubRoute.hf_inference,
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
  client = Crig::Providers::HuggingFace.new("hf-key").config.with_base_url("http://127.0.0.1:#{address.port}").with_sub_route(subprovider).client
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "Hugging Face client media factories" do
  it "transcribes on the model-addressed route, as a multipart upload" do
    body = %({"text":"router transcript","usage":{"type":"tokens","input_tokens":3,"output_tokens":1,"total_tokens":4}})
    with_huggingface_media_reply(body) do |client, requests, bodies|
      model = client.transcription(Crig::Providers::HuggingFace::WHISPER_LARGE_V3)
      model.name.should eq("huggingface")
      model.id.should eq("openai/whisper-large-v3")
      reply = model.call(Crig::TranscriptionRequest.new("abc".to_slice, "clip.mp3", "en"))
        .as(Crig::TranscriptionResponse)
      reply.text.should eq("router transcript")
      reply.provider.should eq("huggingface")
      reply.usage.total_tokens.should eq(4)

      posted = requests.first
      # `model_is_modality_path` puts the model in the URL (upstream's shared
      # transcription body still carries the `model` form field).
      posted.resource.should eq("/openai/whisper-large-v3")
      posted.headers["Authorization"].should eq("Bearer hf-key")
      posted.headers["Content-Type"].should start_with("multipart/form-data;")
      bodies.first.should contain("openai/whisper-large-v3")
      bodies.first.should contain("clip.mp3")
      bodies.first.should contain("en")
    end
  end

  it "generates an image with the router's own body and byte reply" do
    with_huggingface_media_reply("PNG-bytes", "image/png") do |client, requests, bodies|
      model = client.image_generation(Crig::Providers::HuggingFace::Flux1)
      model.name.should eq("huggingface")
      model.id.should eq("black-forest-labs/FLUX.1-dev")
      reply = model.call(Crig::ImageGenerationRequest.new("draw", 256, 512))
        .as(Crig::ImageGenerationResponse)
      reply.image.should eq("PNG-bytes".to_slice)
      reply.provider.should eq("huggingface")
      # The reply is the image itself, so there is no document to restate.
      reply.raw.raw.should be_nil

      posted = requests.first
      posted.resource.should eq("/black-forest-labs/FLUX.1-dev")
      JSON.parse(bodies.first).should eq(
        JSON.parse(%({"inputs":"draw","parameters":{"width":256,"height":512}})),
      )
    end
  end

  it "refuses both media endpoints on a sub-provider that does not serve them" do
    # Upstream `OpenAIConfig#modality_uri`: only the router's own inference
    # backend serves endpoints that address the model through the URL.
    with_huggingface_media_reply(%({}), subprovider: Crig::Providers::OpenAI::Wire::SubRoute.together) do |client, requests, _bodies|
      transcription_error = expect_raises(Crig::Client::ProviderClientError) do
        client.transcription(Crig::Providers::HuggingFace::WHISPER_LARGE_V3)
          .call(Crig::TranscriptionRequest.new("audio".to_slice, "speech.wav"))
      end
      transcription_error.message.should eq("transcription endpoint is not supported yet for together")

      image_error = expect_raises(Crig::Client::ProviderClientError) do
        client.image_generation(Crig::Providers::HuggingFace::Flux1)
          .call(Crig::ImageGenerationRequest.new("draw", 256, 256))
      end
      image_error.message.should eq("image generation endpoint is not supported yet for together")

      # Neither refusal spends a request.
      requests.should be_empty
    end
  end

  it "preserves the rejected reply on the unified error" do
    body = %({"error":"boom"})
    with_huggingface_media_reply(body, status: 429) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.image_generation(Crig::Providers::HuggingFace::Flux1)
          .call(Crig::ImageGenerationRequest.new("draw", 256, 256))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(429)
      error.provider_response_body.should eq(body)
      requests.size.should eq(1)
    end
  end
end
