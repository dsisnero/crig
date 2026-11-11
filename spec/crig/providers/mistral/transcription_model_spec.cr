require "../../../spec_helper"

describe Crig::Providers::Mistral::TranscriptionModel do
  it "transcribes the built request through the shared wire" do
    body = nil
    server = HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end) || ""
      context.response.content_type = "application/json"
      context.response.print(%({"model":"voxtral-small-latest","text":"built transcript","usage":{}}))
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    Fiber.yield

    client = Crig::Providers::Mistral::Client.new("mistral-key", "http://127.0.0.1:#{address.port}")
    response = client.transcription_model(Crig::Providers::Mistral::VOXTRAL_SMALL)
      .transcription_request
      .filename("clip.wav")
      .data("abc".to_slice)
      .language("fr")
      .send

    response.text.should eq("built transcript")
    response.provider.should eq("mistral")
    body.not_nil!.should contain("voxtral-small-latest")
    body.not_nil!.should contain("clip.wav")
    body.not_nil!.should contain("fr")

    server.close
  end

  it "surfaces a rejected reply through the builder" do
    server = HTTP::Server.new do |context|
      context.request.body.try(&.gets_to_end)
      context.response.status_code = 503
      context.response.content_type = "application/json"
      context.response.print(%({"error":{"message":"boom"}}))
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    Fiber.yield

    client = Crig::Providers::Mistral::Client.new("mistral-key", "http://127.0.0.1:#{address.port}")
    error = expect_raises(Crig::ProviderError) do
      client.transcription_model(Crig::Providers::Mistral::VOXTRAL_MINI)
        .transcription(Crig::TranscriptionRequest.new(Bytes.new(16, 0_u8), "speech.wav"))
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq(%({"error":{"message":"boom"}}))

    server.close
  end
end
