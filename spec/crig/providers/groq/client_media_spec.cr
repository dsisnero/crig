require "../../../spec_helper"

# Groq is the OpenAI client on the GROQ dialect upstream (`providers/groq.rs`'s
# `openai_vendor!` and `client/openai.rs`): its transcription factory binds the
# shared multipart wire to the transport, so the base URL's `/openai/v1`
# segment is the route and the reply's `x-request-id` is the transport's id.
private def with_groq_media_reply(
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
    context.response.headers["x-request-id"] = "groq-media-request"
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  client = Crig::Providers::Groq::Client.new("groq-key", "http://127.0.0.1:#{address.port}/openai/v1")
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "Groq client media factories" do
  it "transcribes through the multipart wire, stamping usage and the canonical span" do
    body = %({"text":"groq transcript","usage":{"type":"tokens","input_tokens":5,"output_tokens":2,"total_tokens":7}})
    with_groq_media_reply(body) do |client, requests, bodies|
      model = client.transcription(Crig::Providers::Groq::WHISPER_LARGE_V3)
      model.name.should eq("groq")
      model.id.should eq("whisper-large-v3")
      response = nil
      subscriber = with_span_capture do
        response = model.call(
          Crig::TranscriptionRequest.new("abc".to_slice, "speech.wav", "en", "hint", 0.2),
        )
      end
      reply = response.as(Crig::TranscriptionResponse)
      reply.text.should eq("groq transcript")
      reply.provider.should eq("groq")
      # The wire names no answered model, so only the reply document carries
      # the one Groq's own dialect reply states.
      reply.model.should be_nil
      reply.provider_request_id.should eq("groq-media-request")
      reply.raw.should eq(JSON.parse(body))
      reply.usage.total_tokens.should eq(7)
      subscriber.records.should contain({"transcription", "gen_ai.usage.input_tokens", "5"})
      subscriber.records.should contain({"transcription", "rig.provider_request_id", "groq-media-request"})

      posted = requests.first
      posted.resource.should eq("/openai/v1/audio/transcriptions")
      posted.headers["Authorization"].should eq("Bearer groq-key")
      posted.headers["Content-Type"].should start_with("multipart/form-data;")
      bodies.first.should contain("whisper-large-v3")
      bodies.first.should contain("speech.wav")
      bodies.first.should contain("hint")
    end
  end

  it "classifies a reply that names no transcript as a decode failure" do
    with_groq_media_reply(%({"message":"bad audio"})) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription(Crig::Providers::Groq::WHISPER_LARGE_V3)
          .call(Crig::TranscriptionRequest.new("abc".to_slice, "a.wav"))
      end
      error.kind.should eq(Crig::ErrorKind::Json)
      error.message.to_s.should contain("text")
      requests.size.should eq(1)
    end
  end

  it "preserves the rejected reply on the unified error" do
    body = %({"error":{"message":"audio too long"}})
    with_groq_media_reply(body, status: 400) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription(Crig::Providers::Groq::WHISPER_LARGE_V3)
          .call(Crig::TranscriptionRequest.new("abc".to_slice, "a.wav"))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(400)
      error.provider_response_body.should eq(body)
      error.provider_request_id.should eq("groq-media-request")
      requests.size.should eq(1)
    end
  end
end
