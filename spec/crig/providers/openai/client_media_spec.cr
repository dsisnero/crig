require "../../../spec_helper"

# Characterizations of client/openai.rs's three media factories: they bind
# the configured wire to the HTTP transport and return a driver Model.
private def with_openai_media_reply(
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
    context.response.headers["x-request-id"] = "media-request"
    context.response.headers["x-media-test"] = "retained"
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/custom/v1")
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "OpenAI client media factories" do
  it "transcribes through the multipart wire, stamping usage and the canonical span" do
    body = %({"text":"hello","usage":{"type":"tokens","input_tokens":5,"output_tokens":2,"total_tokens":7}})
    with_openai_media_reply(body) do |client, requests, bodies|
      model = client.transcription("gpt-4o-transcribe")
      model.name.should eq("openai")
      model.id.should eq("gpt-4o-transcribe")
      response = nil
      subscriber = with_span_capture do
        response = model.call(Crig::TranscriptionRequest.new("abc".to_slice, "speech.wav", "en"))
      end
      reply = response.as(Crig::TranscriptionResponse)
      reply.text.should eq("hello")
      reply.provider.should eq("openai")
      reply.provider_request_id.should eq("media-request")
      reply.raw.should eq(JSON.parse(body))
      reply.usage.total_tokens.should eq(7)
      subscriber.records.should contain({"transcription", "gen_ai.usage.input_tokens", "5"})
      subscriber.records.should contain({"transcription", "rig.provider_request_id", "media-request"})
      requests.first.resource.should eq("/custom/v1/audio/transcriptions")
      requests.first.headers["Authorization"].should eq("Bearer test-key")
      requests.first.headers["Content-Type"].should start_with("multipart/form-data;")
      bodies.first.should contain("speech.wav")
      bodies.first.should contain("abc")
      bodies.first.should contain("gpt-4o-transcribe")
    end
  end

  it "generates images through the wire without injecting response_format" do
    body = %({"data":[{"b64_json":"aGk="}]})
    with_openai_media_reply(body) do |client, requests, bodies|
      model = client.image_generation("dall-e-3")
      model.name.should eq("openai")
      model.id.should eq("dall-e-3")
      response = nil
      subscriber = with_span_capture do
        response = model.call(Crig::ImageGenerationRequest.new("a tree", 512, 768))
      end
      reply = response.as(Crig::ImageGenerationResponse)
      String.new(reply.image).should eq("hi")
      reply.provider.should eq("openai")
      reply.provider_request_id.should eq("media-request")
      reply.raw.should eq(JSON.parse(body))
      subscriber.records.should contain({"image_generation", "rig.provider_request_id", "media-request"})
      requests.first.resource.should eq("/custom/v1/images/generations")
      requests.first.headers["Authorization"].should eq("Bearer test-key")
      JSON.parse(bodies.first).should eq(JSON.parse(%({"model":"dall-e-3","prompt":"a tree","size":"512x768"})))
    end
  end

  it "generates binary speech through the wire and records its request id" do
    with_openai_media_reply("\u0000\u00ffaudio", "application/octet-stream") do |client, requests, bodies|
      model = client.audio_generation("tts-1")
      model.name.should eq("openai")
      model.id.should eq("tts-1")
      response = nil
      subscriber = with_span_capture do
        response = model.call(Crig::AudioGenerationRequest.new("hi", "alloy", 1.25_f32))
      end
      reply = response.as(Crig::AudioGenerationResponse)
      reply.audio.should eq("\u0000\u00ffaudio".to_slice)
      reply.provider.should eq("openai")
      reply.provider_request_id.should eq("media-request")
      reply.raw.raw.should be_nil
      subscriber.records.should contain({"audio_generation", "rig.provider_request_id", "media-request"})
      requests.first.resource.should eq("/custom/v1/audio/speech")
      requests.first.headers["Authorization"].should eq("Bearer test-key")
      JSON.parse(bodies.first).should eq(JSON.parse(%({"model":"tts-1","input":"hi","voice":"alloy","speed":1.25})))
    end
  end

  it "preserves the failed reply on the unified error for all three operations" do
    body = %({"error":{"message":"slow down"}})
    with_openai_media_reply(body, status: 429) do |client, requests, _bodies|
      errors = [] of Crig::ProviderError
      subscriber = with_span_capture do
        begin
          client.transcription("whisper-1").call(Crig::TranscriptionRequest.new("abc".to_slice, "a.wav"))
        rescue error : Crig::ProviderError
          errors << error
        end
        begin
          client.image_generation("gpt-image-1").call(Crig::ImageGenerationRequest.new("hi", 512, 512))
        rescue error : Crig::ProviderError
          errors << error
        end
        begin
          client.audio_generation("tts-1").call(Crig::AudioGenerationRequest.new("hi", "alloy", 1.0_f32))
        rescue error : Crig::ProviderError
          errors << error
        end
      end
      ["transcription", "image_generation", "audio_generation"].each do |operation|
        subscriber.records.should contain({operation, "rig.provider_request_id", "media-request"})
      end
      errors.size.should eq(3)
      requests.size.should eq(3)
      errors.each do |error|
        error.kind.should eq(Crig::ErrorKind::ProviderResponse)
        error.provider_response_status.should eq(429)
        error.provider_response_body.should eq(body)
        error.provider_response_headers.not_nil!["x-media-test"].should eq("retained")
        error.provider_request_id.should eq("media-request")
        error.retryable?.should be_true
      end
    end
  end

  it "classifies a successful transcription envelope missing text as a decode error" do
    # The upstream TranscriptionsDecoder decodes TranscriptionResponse directly;
    # a 200 envelope lacking its required text is Json, not an HTTP verdict.
    with_openai_media_reply(%({"error":{"message":"bad transcription"}})) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription("whisper-1").call(Crig::TranscriptionRequest.new("abc".to_slice, "a.wav"))
      end
      error.kind.should eq(Crig::ErrorKind::Json)
      error.message.to_s.should contain("text")
      error.retryable?.should be_false
      requests.size.should eq(1)
    end
  end

  it "rejects nonobject transcription parameters before issuing an HTTP request" do
    with_openai_media_reply(%({"text":"unused"})) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription_model("whisper-1").transcription(
          Crig::TranscriptionRequest.new("abc".to_slice, "a.wav", additional_params: JSON.parse("[]")),
        )
      end
      error.kind.should eq(Crig::ErrorKind::Request)
      requests.should be_empty
    end
  end
end
