require "../../../spec_helper"

# Gemini is the one media provider whose wires are its own rather than the
# OpenAI-shaped ones (upstream `providers/gemini/transcription.rs` and
# `image_generation.rs`): both are `generateContent` calls, one with the audio
# inline under a transcription instruction, the other asked for image output.
# These cells drive the factories end to end over loopback.
private def with_gemini_media_reply(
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
  client = Crig::Providers::Gemini::Client.new("gemini-key", "http://127.0.0.1:#{address.port}")
  begin
    yield client, requests, bodies
  ensure
    server.close
  end
end

describe "Gemini client media factories" do
  it "transcribes through generate_content's inline audio" do
    body = %({"candidates":[{"content":{"role":"model","parts":[{"text":"gemini transcript"}]}}],"modelVersion":"gemini-3-flash-preview","responseId":"resp-1","usageMetadata":{"promptTokenCount":4,"candidatesTokenCount":2,"totalTokenCount":6}})
    with_gemini_media_reply(body) do |client, requests, bodies|
      model = client.transcription("gemini-3-flash-preview")
      model.name.should eq("gcp.gemini")
      model.id.should eq("gemini-3-flash-preview")
      response = nil
      subscriber = with_span_capture do
        response = model.call(Crig::TranscriptionRequest.new("abc".to_slice, "clip.wav", "en"))
      end
      reply = response.as(Crig::TranscriptionResponse)
      reply.text.should eq("gemini transcript")
      reply.provider.should eq("gcp.gemini")
      reply.model.should eq("gemini-3-flash-preview")
      reply.response_id.should eq("resp-1")
      reply.usage.total_tokens.should eq(6)
      # Gemini reports both identities in the reply document, and the span
      # carries them with the usage counters it normalizes.
      subscriber.records.should contain({"transcription", "gen_ai.response.id", "resp-1"})
      subscriber.records.should contain({"transcription", "gen_ai.response.model", "gemini-3-flash-preview"})
      subscriber.records.should contain({"transcription", "gen_ai.usage.input_tokens", "4"})

      posted = requests.first
      posted.resource.should eq("/v1beta/models/gemini-3-flash-preview:generateContent?key=gemini-key")
      posted.headers["Content-Type"].should eq("application/json")
      payload = JSON.parse(bodies.first)
      payload["contents"][0]["parts"][0]["inlineData"]["mimeType"].as_s.should eq("audio/wav")
      Base64.decode_string(payload["contents"][0]["parts"][0]["inlineData"]["data"].as_s).should eq("abc")
    end
  end

  it "generates an image through generate_content's image modality" do
    body = %({"candidates":[{"content":{"role":"model","parts":[{"inlineData":{"mimeType":"image/png","data":"#{Base64.strict_encode("png-bytes")}"}}]}}],"modelVersion":"gemini-2.5-flash-image","responseId":"img-1"})
    with_gemini_media_reply(body) do |client, requests, bodies|
      model = client.image_generation(Crig::Providers::Gemini::GEMINI_2_5_FLASH_IMAGE)
      model.name.should eq("gcp.gemini")
      model.id.should eq("gemini-2.5-flash-image")
      reply = model.call(Crig::ImageGenerationRequest.new("a red circle", 1024, 1024))
        .as(Crig::ImageGenerationResponse)
      reply.image.should eq("png-bytes".to_slice)
      reply.model.should eq("gemini-2.5-flash-image")
      reply.response_id.should eq("img-1")

      posted = requests.first
      posted.resource.should eq("/v1beta/models/gemini-2.5-flash-image:generateContent?key=gemini-key")
      payload = JSON.parse(bodies.first)
      payload["contents"][0]["parts"][0]["text"].as_s.should eq("a red circle")
      payload["generationConfig"]["responseModalities"].should eq(JSON.parse(%(["IMAGE"])))
      payload["generationConfig"]["imageConfig"]["aspectRatio"].as_s.should eq("1:1")
    end
  end

  it "keeps the compatibility adapters on the same wires" do
    body = %({"candidates":[{"content":{"role":"model","parts":[{"text":"adapter transcript"}]}}],"responseId":"resp-2"})
    with_gemini_media_reply(body) do |client, requests, _bodies|
      adapter = client.transcription_model("gemini-3-flash-preview")
      adapter.model.should eq("gemini-3-flash-preview")
      reply = adapter.transcription_request
        .filename("clip.mp3")
        .data("abc".to_slice)
        .send
      reply.text.should eq("adapter transcript")
      reply.provider.should eq("gcp.gemini")
      requests.first.resource.should contain("gemini-3-flash-preview:generateContent")
    end
  end

  it "preserves a rejected reply as the unified error" do
    body = %({"error":{"code":503,"message":"boom","status":"UNAVAILABLE"}})
    with_gemini_media_reply(body, status: 503) do |client, requests, _bodies|
      error = expect_raises(Crig::ProviderError) do
        client.transcription("gemini-3-flash-preview")
          .call(Crig::TranscriptionRequest.new("abc".to_slice, "clip.mp3"))
      end
      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(body)
      requests.size.should eq(1)
    end
  end
end
