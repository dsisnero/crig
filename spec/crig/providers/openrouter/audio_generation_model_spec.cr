require "../../../spec_helper"

describe Crig::Providers::OpenRouter::AudioGenerationModel do
  it "builds the request and generates speech through the shared wire" do
    posted = [] of String
    server = HTTP::Server.new do |context|
      posted << (context.request.body.try(&.gets_to_end) || "")
      context.response.content_type = "application/octet-stream"
      context.response.print("builder-audio")
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    Fiber.yield

    client = Crig::Providers::OpenRouter::Client.new(
      Crig::BearerAuth.new("sk-or-test"),
      "http://127.0.0.1:#{address.port}/api/v1",
    )
    response = client.audio_generation_model(Crig::Providers::OpenRouter::VOXTRAL_MINI_TTS)
      .audio_generation_request
      .text("hello")
      .voice("alloy")
      .speed(1.5_f32)
      .send

    String.new(response.audio).should eq("builder-audio")
    response.provider.should eq("openrouter")
    JSON.parse(posted.first).should eq(
      JSON.parse(%({"model":"mistralai/voxtral-mini-tts-2603","input":"hello","voice":"alloy","speed":1.5})),
    )

    server.close
  end
end
