require "../../../spec_helper"

describe Crig::Providers::Azure::AudioGenerationModel do
  it "posts azure audio generation requests" do
    path = "/openai/deployments/#{Crig::Providers::Azure::GPT_4O}/audio/speech?api-version=2024-10-21"
    server = FakeAzureJsonServer.new(path) do |_request|
      {
        content_type: "application/octet-stream",
        body:         "azure-audio",
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Azure::Client.builder
      .api_key(Crig::Providers::Azure::AzureOpenAIAuth.api_key("azure-key"))
      .azure_endpoint("http://127.0.0.1:#{address.port}")
      .build
    response = client.audio_generation_model(Crig::Providers::Azure::GPT_4O)
      .audio_generation(Crig::AudioGenerationRequest.new("hello", "alloy", 1.0_f32))

    String.new(response.audio).should eq("azure-audio")
    response.provider.should eq("azure.openai")
    server.requests.first["voice"].as_s.should eq("alloy")

    http_server.close
  end
end
