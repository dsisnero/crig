require "../../../spec_helper"

describe Crig::Providers::OpenAI::TranscriptionModel do
  it "posts multipart transcription requests and parses the returned text" do
    server = FakeOpenAITranscriptionServer.new do |_parts|
      {
        content_type: "application/json",
        body:         %({"text":"hello world"}),
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    response = client.transcription_model(Crig::Providers::OpenAI::WHISPER_1)
      .transcription(Crig::TranscriptionRequest.new("abc".to_slice, "speech.wav", "en", "hint", 0.2))

    response.text.should eq("hello world")
    response.provider.should eq("openai")
    model_part = server.parts.find { |part| part[:name] == "model" }.not_nil!
    file_part = server.parts.find { |part| part[:name] == "file" }.not_nil!
    language_part = server.parts.find { |part| part[:name] == "language" }.not_nil!
    prompt_part = server.parts.find { |part| part[:name] == "prompt" }.not_nil!
    temperature_part = server.parts.find { |part| part[:name] == "temperature" }.not_nil!

    model_part[:body].should eq(Crig::Providers::OpenAI::WHISPER_1)
    file_part[:body].should eq("abc")
    file_part[:filename].should eq("speech.wav")
    language_part[:body].should eq("en")
    prompt_part[:body].should eq("hint")
    temperature_part[:body].should eq("0.2")

    http_server.close
  end

  it "forwards additional transcription params and surfaces provider errors" do
    server = FakeOpenAITranscriptionServer.new do |_parts|
      {
        content_type: "application/json",
        body:         %({"error":{"message":"bad transcription"}}),
        status_code:  400,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")

    error = expect_raises(Crig::ProviderError) do
      client.transcription_model(Crig::Providers::OpenAI::WHISPER_1)
        .transcription(
          Crig::TranscriptionRequest.new(
            "abc".to_slice,
            "speech.wav",
            additional_params: JSON.parse(%({"temperature_fallback":"0.4"}))
          )
        )
    end
    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(400)
    error.provider_response_body.should eq(%({"error":{"message":"bad transcription"}}))

    additional_part = server.parts.find { |part| part[:name] == "temperature_fallback" }.not_nil!
    additional_part[:body].should eq("0.4")

    http_server.close
  end
end
