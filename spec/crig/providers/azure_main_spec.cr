require "../../spec_helper"
describe Crig::Providers::Azure::Client do
  it "supports azure client builders and token default auth" do
    client = Crig::Providers::Azure::Client.builder
      .api_key("token-value")
      .azure_endpoint("https://example.openai.azure.com")
      .api_version("2024-10-01-preview")
      .build

    client.endpoint.should eq("https://example.openai.azure.com")
    client.api_version.should eq("2024-10-01-preview")
    client.auth.kind.should eq(Crig::Providers::Azure::AzureOpenAIAuth::Kind::Token)
  end

  it "posts azure embedding requests against deployment endpoints" do
    path = "/openai/deployments/#{Crig::Providers::Azure::TEXT_EMBEDDING_3_SMALL}/embeddings?api-version=2024-10-21"
    server = FakeAzureJsonServer.new(path) do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],
          "model":"text-embedding-3-small",
          "usage":{"prompt_tokens":1,"completion_tokens":0,"total_tokens":1}
        }),
        status_code: nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Azure::Client.builder
      .api_key(Crig::Providers::Azure::AzureOpenAIAuth.api_key("azure-key"))
      .azure_endpoint("http://127.0.0.1:#{address.port}")
      .build
    model = client.embedding_model(Crig::Providers::Azure::TEXT_EMBEDDING_3_SMALL)
    embeddings = model.embed_texts(["alpha"])

    embeddings.first.document.should eq("alpha")
    embeddings.first.vec.should eq([0.1, 0.2])
    server.requests.first["dimensions"].as_i.should eq(1536)
    server.headers.first["api-key"].should eq("azure-key")

    http_server.close
  end

  it "posts azure chat completion requests and parses the returned response" do
    path = "/openai/deployments/#{Crig::Providers::Azure::GPT_4O}/chat/completions?api-version=2024-10-21"
    server = FakeAzureJsonServer.new(path) do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"chatcmpl-azure",
          "object":"chat.completion",
          "created":1,
          "model":"gpt-4o",
          "choices":[
            {
              "index":0,
              "message":{"role":"assistant","content":"azure answer"},
              "finish_reason":"stop"
            }
          ],
          "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
        }),
        status_code: nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Azure::Client.builder
      .api_key(Crig::Providers::Azure::AzureOpenAIAuth.api_key("azure-key"))
      .azure_endpoint("http://127.0.0.1:#{address.port}")
      .build
    response = client.completion_model(Crig::Providers::Azure::GPT_4O)
      .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    response.choice.first.text.not_nil!.text.should eq("azure answer")
    server.requests.first["model"].as_s.should eq(Crig::Providers::Azure::GPT_4O)

    http_server.close
  end
end
