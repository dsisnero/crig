require "../../../spec_helper"

# Azure is the OpenAI client on the AZURE dialect upstream
# (`providers/azure.rs`'s openai_vendor! and `client/openai.rs`).
private def with_azure_media_reply(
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
    context.response.headers["apim-request-id"] = "azure-media-request"
    context.response.headers["Retry-After"] = "21"
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  builder = Crig::Providers::Azure::Client.builder
    .api_key(Crig::Providers::Azure::AzureOpenAIAuth.api_key("azure-key"))
    .azure_endpoint("http://127.0.0.1:#{address.port}/resource")
    .api_version("2024-10-21")
  begin
    yield builder, requests, bodies
  ensure
    server.close
  end
end

private def azure_media_env(values : Hash(String, String?), &)
  previous = values.keys.to_h { |key| {key, ENV[key]?} }
  values.each do |key, value|
    if value
      ENV[key] = value
    else
      ENV.delete(key)
    end
  end
  begin
    yield
  ensure
    previous.each do |key, value|
      if value
        ENV[key] = value
      else
        ENV.delete(key)
      end
    end
  end
end

describe "Azure client media factories" do
  it "uses the deployment translation wire with bearer auth, language and stamped token usage" do
    body = %({"text":"azure transcript","usage":{"type":"tokens","input_tokens":5,"output_tokens":2,"total_tokens":7}})
    with_azure_media_reply(body) do |builder, requests, bodies|
      client = builder.api_key(Crig::Providers::Azure::AzureOpenAIAuth.token("azure-token")).build
      model = client.transcription("speech-deployment")
      model.name.should eq("azure.openai")
      model.id.should eq("speech-deployment")
      response = nil
      capture = with_span_capture do
        response = model.call(Crig::TranscriptionRequest.new("abc".to_slice, "speech.wav", "en", "hint", 0.2))
      end
      reply = response.as(Crig::TranscriptionResponse)
      reply.text.should eq("azure transcript")
      reply.provider.should eq("azure.openai")
      reply.provider_request_id.should be_nil
      reply.raw.should eq(JSON.parse(body))
      reply.usage.total_tokens.should eq(7)
      capture.records.should contain({"transcription", "gen_ai.usage.input_tokens", "5"})
      capture.spans.map { |attributes, _id| attributes.metadata.name }.should contain("transcription")
      requests.first.resource.should eq("/resource/openai/deployments/speech-deployment/audio/translations?api-version=2024-10-21")
      requests.first.headers["Authorization"].should eq("Bearer azure-token")
      requests.first.headers["api-key"]?.should be_nil
      requests.first.headers["Content-Type"].should start_with("multipart/form-data;")
      bodies.first.should contain("speech.wav")
      bodies.first.should contain("abc")
      bodies.first.should contain("name=\"language\"")
      bodies.first.should contain("\r\nen\r\n")
      bodies.first.should_not contain("name=\"model\"")
    end
  end

  it "uses the deployment image wire with an api-key and no injected response_format" do
    body = %({"data":[{"b64_json":"aGk="}]})
    with_azure_media_reply(body) do |builder, requests, bodies|
      model = builder.build.image_generation("image-deployment")
      model.name.should eq("azure.openai")
      model.id.should eq("image-deployment")
      response = nil
      capture = with_span_capture do
        response = model.call(Crig::ImageGenerationRequest.new("a tree", 512, 768))
      end
      reply = response.as(Crig::ImageGenerationResponse)
      String.new(reply.image).should eq("hi")
      reply.provider.should eq("azure.openai")
      reply.provider_request_id.should be_nil
      reply.raw.should eq(JSON.parse(body))
      capture.spans.map { |attributes, _id| attributes.metadata.name }.should contain("image_generation")
      requests.first.resource.should eq("/resource/openai/deployments/image-deployment/images/generations?api-version=2024-10-21")
      requests.first.headers["api-key"].should eq("azure-key")
      requests.first.headers["Authorization"]?.should be_nil
      JSON.parse(bodies.first).should eq(JSON.parse(%({"model":"image-deployment","prompt":"a tree","size":"512x768"})))
    end
  end

  it "carries the speech endpoint's version through every builder setter and the legacy adapter" do
    with_azure_media_reply("binary\u0000audio", "application/octet-stream") do |builder, requests, bodies|
      client = builder.audio_api_version("2025-04-01-preview")
        .api_key(Crig::Providers::Azure::AzureOpenAIAuth.token("speech-token"))
        .azure_endpoint(builder.endpoint.as(String))
        .api_version("2024-10-21")
        .build
      client.audio_api_version.should eq("2025-04-01-preview")
      client.config.api_version.should eq("2024-10-21")
      model = client.audio_generation("voice-deployment")
      model.name.should eq("azure.openai")
      model.id.should eq("voice-deployment")
      response = nil
      capture = with_span_capture do
        response = client.audio_generation_model("voice-deployment")
          .audio_generation_request.text("hi").voice("alloy").speed(1.25_f32)
          .additional_params(JSON.parse(%({"response_format":"wav"}))).send
      end
      reply = response.as(Crig::AudioGenerationResponse)
      reply.audio.should eq("binary\u0000audio".to_slice)
      reply.provider.should eq("azure.openai")
      reply.provider_request_id.should be_nil
      reply.raw.raw.should be_nil
      capture.spans.map { |attributes, _id| attributes.metadata.name }.should contain("audio_generation")
      requests.first.resource.should eq("/resource/openai/deployments/voice-deployment/audio/speech?api-version=2025-04-01-preview")
      requests.first.headers["Authorization"].should eq("Bearer speech-token")
      JSON.parse(bodies.first).should eq(JSON.parse(%({"model":"voice-deployment","input":"hi","voice":"alloy","speed":1.25,"response_format":"wav"})))
    end
  end

  it "preserves rejected media replies and emits canonical spans" do
    body = %({"error":{"message":"slow down"}})
    with_azure_media_reply(body, status: 429) do |builder, requests, _bodies|
      client = builder.build
      errors = [] of Crig::ProviderError
      capture = with_span_capture do
        begin
          client.transcription_model("speech").transcription(Crig::TranscriptionRequest.new("abc".to_slice, "a.wav"))
        rescue error : Crig::ProviderError
          errors << error
        end
        begin
          client.image_generation_model("image").image_generation(Crig::ImageGenerationRequest.new("hi", 512, 512))
        rescue error : Crig::ProviderError
          errors << error
        end
        begin
          client.audio_generation_model("voice").audio_generation(Crig::AudioGenerationRequest.new("hi", "alloy", 1.0_f32))
        rescue error : Crig::ProviderError
          errors << error
        end
      end
      requests.size.should eq(3)
      errors.size.should eq(3)
      errors.each do |error|
        error.kind.should eq(Crig::ErrorKind::ProviderResponse)
        error.provider_response_status.should eq(429)
        error.provider_response_body.should eq(body)
        error.provider_response_headers.not_nil!["Retry-After"].should eq("21")
        error.provider_response_headers.not_nil!["apim-request-id"].should eq("azure-media-request")
        # Upstream AZURE leaves request_id_header unset.
        error.provider_request_id.should be_nil
        error.retryable?.should be_true
      end
      ["transcription", "image_generation", "audio_generation"].each do |operation|
        capture.spans.map { |attributes, _id| attributes.metadata.name }.should contain(operation)
      end
    end
  end

  it "reads Azure's speech version from the environment and defaults it independently" do
    azure_media_env({
      "AZURE_API_KEY"           => "synthetic-key",
      "AZURE_TOKEN"             => nil,
      "AZURE_ENDPOINT"          => "https://example.openai.azure.com",
      "AZURE_API_VERSION"       => "2024-10-21",
      "AZURE_AUDIO_API_VERSION" => nil,
    }) do
      client = Crig::Providers::Azure::Client.from_env
      client.config.speech_api_version.should eq("2025-04-01-preview")
      client.config.api_version.should eq("2024-10-21")
      ENV["AZURE_AUDIO_API_VERSION"] = "2026-01-01-preview"
      client = Crig::Providers::Azure::Client.from_env
      client.config.speech_api_version.should eq("2026-01-01-preview")
      client.config.api_version.should eq("2024-10-21")
    end
  end
end
