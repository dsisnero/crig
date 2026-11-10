require "../../../spec_helper"

describe Crig::Providers::Azure::ImageGenerationModel do
  it "posts azure image generation requests" do
    path = "/openai/deployments/#{Crig::Providers::Azure::GPT_4O}/images/generations?api-version=2024-10-21"
    encoded = Base64.strict_encode("azure-image")
    server = FakeAzureJsonServer.new(path) do |_request|
      {
        content_type: "application/json",
        body:         %({"created":1,"data":[{"b64_json":"#{encoded}"}]}),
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
    response = client.image_generation_model(Crig::Providers::Azure::GPT_4O)
      .image_generation(Crig::ImageGenerationRequest.new("A cat", 512, 512))

    String.new(response.image).should eq("azure-image")
    response.provider.should eq("azure.openai")
    server.requests.first["response_format"]?.should be_nil

    http_server.close
  end
end
