require "../../../spec_helper"

describe Crig::Providers::OpenRouter::TranscriptionModel do
  it "builds the request and transcribes through the gateway's wire" do
    server = HTTP::Server.new do |context|
      context.request.body.try(&.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({"text":"builder transcript"}))
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    Fiber.yield

    client = Crig::Providers::OpenRouter::Client.new(
      Crig::BearerAuth.new("sk-or-test"),
      "http://127.0.0.1:#{address.port}/api/v1",
    )
    response = client.transcription_model(Crig::Providers::OpenRouter::CHIRP_3)
      .transcription_request
      .filename("note.webm")
      .data("abc".to_slice)
      .language("en")
      .send

    response.text.should eq("builder transcript")
    response.provider.should eq("openrouter")
    response.raw["text"].as_s.should eq("builder transcript")

    server.close
  end
end
