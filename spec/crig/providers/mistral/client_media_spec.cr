require "../../../spec_helper"

# Mistral is the OpenAI client on the MISTRAL dialect upstream
# (`providers/mistral/mod.rs`'s `openai_vendor!` and `client/openai.rs`): its
# transcription factory binds the shared multipart wire to the transport, so
# the dialect's own `/v1/audio/transcriptions` route is used and
# `mistral-correlation-id` is the transport's request id.
private def with_mistral_media_reply(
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
    context.response.headers["mistral-correlation-id"] = "mistral-media-request"
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  client = Crig::Providers::Mistral::Client.new("mistral-key", "http://127.0.0.1:#{address.port}")
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "Mistral client media factories" do
  it "transcribes through the dialect's own route and stamps the correlation id" do
    body = %({"model":"voxtral-mini-latest","text":"mistral transcript","language":"en",) +
           %("segments":[{"text":"mistral transcript","start":0.2,"end":4.6,"speaker_id":"speaker_1",) +
           %("type":"transcription_segment"}],) +
           %("usage":{"prompt_audio_seconds":5,"prompt_tokens":5,"total_tokens":404,"completion_tokens":24}})
    with_mistral_media_reply(body) do |client, requests, bodies|
      model = client.transcription(Crig::Providers::Mistral::VOXTRAL_MINI)
      model.name.should eq("mistral")
      model.id.should eq("voxtral-mini-latest")
      response = nil
      subscriber = with_span_capture do
        response = model.call(
          Crig::TranscriptionRequest.new("abc".to_slice, "speech.wav", "en"),
        )
      end
      reply = response.as(Crig::TranscriptionResponse)
      reply.text.should eq("mistral transcript")
      reply.provider.should eq("mistral")
      # The wire response names no model, so the decoder reports none; the
      # reply document keeps it.
      reply.model.should be_nil
      reply.provider_request_id.should eq("mistral-media-request")
      # The dialect's usage is not the wire's tagged shape, so no token usage
      # is invented; the reply document keeps everything it reported.
      reply.usage.is_reported?.should be_false
      reply.raw.should eq(JSON.parse(body))
      subscriber.records.should contain({"transcription", "rig.provider_request_id", "mistral-media-request"})

      # Upstream leaves Mistral's diarization and audio-second metadata in
      # `TranscriptionResponse::raw` (`mistral/transcription.rs` says so); the
      # document arrives whole, so both stay readable.
      reply.raw["segments"].as_a.first["speaker_id"].as_s.should eq("speaker_1")
      reply.raw["usage"]["prompt_audio_seconds"].as_i.should eq(5)
      reply.raw["language"].as_s.should eq("en")

      posted = requests.first
      posted.resource.should eq("/v1/audio/transcriptions")
      posted.headers["Authorization"].should eq("Bearer mistral-key")
      posted.headers["Content-Type"].should start_with("multipart/form-data;")
      bodies.first.should contain("voxtral-mini-latest")
      bodies.first.should contain("speech.wav")
      bodies.first.should contain("en")
    end
  end

  it "preserves a non-success response status and body" do
    body = %({"error":{"message":"boom"}})
    with_mistral_media_reply(body, status: 503) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription(Crig::Providers::Mistral::VOXTRAL_MINI)
          .call(Crig::TranscriptionRequest.new(Bytes.new(16, 0_u8), "speech.wav"))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(body)
      error.provider_request_id.should eq("mistral-media-request")
      requests.size.should eq(1)
    end
  end
end
