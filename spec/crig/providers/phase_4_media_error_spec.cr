require "../../spec_helper"

private def phase_4_error_server(body : String = %({"error":{"message":"transport failed"}}))
  server = FakeProviderErrorServer.new(429, body, HTTP::Headers{"Retry-After" => "21"})
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}"}
end

private def expect_phase_4_error_fields(error : Crig::AudioGenerationError | Crig::ImageGenerationError | Crig::TranscriptionError | Crig::Completion::CompletionError | Crig::ProviderError, body : String)
  error.provider_response_status.should eq(429)
  error.provider_response_body.should eq(body)
  error.provider_response_headers.not_nil!["Retry-After"].should eq("21")
end

private def expect_phase_4_http_error(error : Crig::AudioGenerationError | Crig::ImageGenerationError | Crig::TranscriptionError | Crig::Completion::CompletionError, body : String)
  error.kind.http_error?.should be_true
  expect_phase_4_error_fields(error, body)
end

private def expect_phase_4_http_error(error : Crig::ProviderError, body : String)
  error.kind.should eq(Crig::ErrorKind::Http)
  expect_phase_4_error_fields(error, body)
end

# A model on the v0.43 wire reports a refused reply as a provider response,
# carrying the status, body and headers the transport saw.
private def expect_phase_4_provider_response(error : Crig::Completion::CompletionError | Crig::ProviderError, body : String)
  error.kind.provider_response?.should be_true
  expect_phase_4_error_fields(error, body)
end

describe "Phase 4 media transport error fidelity" do
  it "preserves HuggingFace completion and streaming HTTP failures" do
    body = %({"error":{"message":"transport failed"}})
    http_server, base_url = phase_4_error_server(body)
    client = Crig::Providers::HuggingFace::Client.new("hf-key", base_url)

    error = expect_raises(Crig::ProviderError) do
      client.completion_model("meta-llama/Meta-Llama-3.1-8B-Instruct")
        .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    end

    expect_phase_4_provider_response(error, body)

    streaming_error = expect_raises(Crig::ProviderError) do
      client.completion_model("meta-llama/Meta-Llama-3.1-8B-Instruct")
        .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    end
    expect_phase_4_provider_response(streaming_error, body)
    http_server.close
  end

  it "preserves Azure transcription, image, and audio HTTP failures" do
    body = %({"error":{"message":"transport failed"}})
    http_server, base_url = phase_4_error_server(body)
    client = Crig::Providers::Azure::Client.builder
      .api_key(Crig::Providers::Azure::AzureOpenAIAuth.api_key("azure-key"))
      .azure_endpoint(base_url)
      .build

    transcription_error = expect_raises(Crig::TranscriptionError) do
      client.transcription_model(Crig::Providers::Azure::GPT_4O)
        .transcription(Crig::TranscriptionRequest.new("audio".to_slice, "speech.wav"))
    end
    expect_phase_4_http_error(transcription_error, body)

    image_error = expect_raises(Crig::ImageGenerationError) do
      client.image_generation_model(Crig::Providers::Azure::GPT_4O)
        .image_generation(Crig::ImageGenerationRequest.new("draw", 256, 256))
    end
    expect_phase_4_http_error(image_error, body)

    audio_error = expect_raises(Crig::AudioGenerationError) do
      client.audio_generation_model(Crig::Providers::Azure::GPT_4O)
        .audio_generation(Crig::AudioGenerationRequest.new("speak", "alloy", 1.0_f32))
    end
    expect_phase_4_http_error(audio_error, body)
    http_server.close
  end

  it "preserves HuggingFace image and transcription HTTP failures" do
    body = %({"error":{"message":"transport failed"}})
    http_server, base_url = phase_4_error_server(body)
    client = Crig::Providers::HuggingFace::Client.new("hf-key", base_url)

    image_error = expect_raises(Crig::ImageGenerationError) do
      client.image_generation_model("black-forest-labs/FLUX.1-schnell")
        .image_generation(Crig::ImageGenerationRequest.new("draw", 256, 256))
    end
    expect_phase_4_http_error(image_error, body)

    transcription_error = expect_raises(Crig::TranscriptionError) do
      client.transcription_model("openai/whisper-large-v3")
        .transcription(Crig::TranscriptionRequest.new("audio".to_slice, "speech.wav"))
    end
    expect_phase_4_http_error(transcription_error, body)
    http_server.close
  end

  it "preserves OpenRouter audio and transcription HTTP failures" do
    body = %({"error":{"message":"transport failed"}})
    http_server, base_url = phase_4_error_server(body)
    client = Crig::Providers::OpenRouter::Client.new("or-key", base_url)

    audio_error = expect_raises(Crig::AudioGenerationError) do
      client.audio_generation_model("openai/gpt-4o-mini-tts")
        .audio_generation(Crig::AudioGenerationRequest.new("speak", "alloy", 1.0_f32))
    end
    expect_phase_4_http_error(audio_error, body)

    transcription_error = expect_raises(Crig::TranscriptionError) do
      client.transcription_model("openai/gpt-4o-mini-transcribe")
        .transcription(Crig::TranscriptionRequest.new("audio".to_slice, "speech.wav"))
    end
    expect_phase_4_http_error(transcription_error, body)
    http_server.close
  end

  it "preserves Hyperbolic image and audio HTTP failures" do
    body = %({"error":{"message":"transport failed"}})
    http_server, base_url = phase_4_error_server(body)
    client = Crig::Providers::Hyperbolic::Client.new("hyperbolic-key", base_url)

    image_error = expect_raises(Crig::ImageGenerationError) do
      client.image_generation_model("image-model")
        .image_generation(Crig::ImageGenerationRequest.new("draw", 256, 256))
    end
    expect_phase_4_http_error(image_error, body)

    audio_error = expect_raises(Crig::AudioGenerationError) do
      client.audio_generation_model("en")
        .audio_generation(Crig::AudioGenerationRequest.new("speak", "alloy", 1.0_f32))
    end
    expect_phase_4_http_error(audio_error, body)
    http_server.close
  end
end
