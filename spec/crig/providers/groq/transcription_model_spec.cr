require "../../../spec_helper"

describe Crig::Providers::Groq::TranscriptionModel do
  it "transcribes the built request through the shared wire" do
    body = nil
    server = HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end) || ""
      context.response.content_type = "application/json"
      context.response.print(%({"text":"built transcript"}))
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    Fiber.yield

    client = Crig::Providers::Groq::Client.new("groq-key", "http://127.0.0.1:#{address.port}/openai/v1")
    response = client.transcription_model(Crig::Providers::Groq::WHISPER_LARGE_V3_TURBO)
      .transcription_request
      .filename("clip.wav")
      .data("abc".to_slice)
      .temperature(0.2)
      .send

    response.text.should eq("built transcript")
    response.provider.should eq("groq")
    body.not_nil!.should contain("whisper-large-v3-turbo")
    body.not_nil!.should contain("clip.wav")

    server.close
  end
end
