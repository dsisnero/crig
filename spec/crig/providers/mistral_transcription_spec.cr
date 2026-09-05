require "../../spec_helper"

describe Crig::Providers::Mistral::TranscriptionModel do
  it "preserves a non-success response status and body" do
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 503
      context.response.content_type = "application/json"
      context.response.print(%({"error":{"message":"boom"}}))
    end
    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.transcription_model(Crig::Providers::Mistral::VOXTRAL_MINI)
    error = expect_raises(Crig::TranscriptionError) do
      model.transcription(Crig::TranscriptionRequest.new(Bytes.new(16, 0_u8), "speech.wav"))
    end

    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq(%({"error":{"message":"boom"}}))
    http_server.close
  end
end
