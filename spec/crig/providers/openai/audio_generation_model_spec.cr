require "../../../spec_helper"

describe Crig::Providers::OpenAI::AudioGenerationModel do
  it "posts audio generation requests and returns binary audio bytes" do
    server = FakeOpenAIAudioGenerationServer.new do |_request|
      {
        content_type: "application/octet-stream",
        body:         "audio-bytes",
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    response = client.audio_generation_model(Crig::Providers::OpenAI::TTS_1)
      .audio_generation(Crig::AudioGenerationRequest.new("hello", "alloy", 1.25_f32))

    String.new(response.audio).should eq("audio-bytes")
    # A byte-only reply keeps no provider document.
    response.raw.raw.should be_nil
    response.provider.should eq("openai")

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::OpenAI::TTS_1)
    posted["input"].as_s.should eq("hello")
    posted["voice"].as_s.should eq("alloy")
    posted["speed"].as_f.should eq(1.25)

    http_server.close
  end

  it "merges additional audio-generation params and surfaces provider errors" do
    server = FakeOpenAIAudioGenerationServer.new do |_request|
      {
        content_type: "text/plain",
        body:         "audio failed",
        status_code:  400,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")

    error = expect_raises(Crig::ProviderError) do
      client.audio_generation_model(Crig::Providers::OpenAI::TTS_1_HD)
        .audio_generation(
          Crig::AudioGenerationRequest.new(
            "hello",
            "alloy",
            1.0_f32,
            JSON.parse(%({"format":"wav"}))
          )
        )
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(400)
    error.provider_response_body.should eq("audio failed")

    posted = server.requests.first
    posted["format"].as_s.should eq("wav")

    http_server.close
  end
end
