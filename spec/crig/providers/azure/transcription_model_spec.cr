require "../../../spec_helper"

describe Crig::Providers::Azure::TranscriptionModel do
  it "posts azure transcription multipart requests" do
    path = "/openai/deployments/#{Crig::Providers::Azure::GPT_4O}/audio/translations?api-version=2024-10-21"
    server = FakeAzureMultipartServer.new(path) do |_parts|
      {
        content_type: "application/json",
        body:         %({"text":"azure transcript"}),
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Azure::Client.builder
      .api_key(Crig::Providers::Azure::AzureOpenAIAuth.token("azure-token"))
      .azure_endpoint("http://127.0.0.1:#{address.port}")
      .build
    response = client.transcription_model(Crig::Providers::Azure::GPT_4O)
      .transcription(Crig::TranscriptionRequest.new("abc".to_slice, "speech.wav", prompt: "hint", temperature: 0.2))

    response.text.should eq("azure transcript")
    response.provider.should eq("azure.openai")
    file_part = server.parts.find { |part| part[:name] == "file" }.not_nil!
    prompt_part = server.parts.find { |part| part[:name] == "prompt" }.not_nil!
    temperature_part = server.parts.find { |part| part[:name] == "temperature" }.not_nil!
    file_part[:filename].should eq("speech.wav")
    prompt_part[:body].should eq("hint")
    temperature_part[:body].should eq("0.2")
    server.headers.first["Authorization"].should eq("Bearer azure-token")

    http_server.close
  end
end
