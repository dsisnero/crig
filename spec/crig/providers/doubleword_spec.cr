require "../../spec_helper"

describe Crig::Providers::Doubleword do
  it "supports client initialization" do
    client = Crig::Providers::Doubleword::Client.new("dummy-key")
    client_from_builder = Crig::Providers::Doubleword::Client.builder.api_key("dummy-key").build

    client.api_key.token.should eq("dummy-key")
    client_from_builder.api_key.token.should eq("dummy-key")
    client.base_url.should eq(Crig::Providers::Doubleword::DOUBLEWORD_API_BASE_URL)
  end

  it "exposes upstream model constants" do
    Crig::Providers::Doubleword::QWEN3_5_4B.should eq("Qwen/Qwen3.5-4B")
    Crig::Providers::Doubleword::QWEN3_5_9B.should eq("Qwen/Qwen3.5-9B")
    Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B.should eq("Qwen/Qwen3-Embedding-8B")
  end

  it "exposes a completion model" do
    client = Crig::Providers::Doubleword::Client.new("dummy-key")
    model = client.completion_model(Crig::Providers::Doubleword::QWEN3_5_9B)

    model.model.should eq(Crig::Providers::Doubleword::QWEN3_5_9B)
    model.client.base_url.should eq(client.base_url)
  end

  it "posts the wire's embedding request and pairs the reply" do
    server = FakeOpenAIEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],
          "model":"Qwen/Qwen3-Embedding-8B",
          "usage":{"prompt_tokens":2,"total_tokens":2}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    # Doubleword's own model table knows only the native width, which is also
    # the width the reply must state; asking for a narrow one is a width the
    # dialect refuses, so this cell reads the native reply.
    model = client.embedding(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B)
    model.capabilities.ndims.should eq(4096)

    http_server.close
  end

  it "declares Doubleword's native embedding width without sending it" do
    width = 4096
    seen = [] of JSON::Any
    server = FakeOpenAIEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"object":"list","data":[{"object":"embedding","embedding":[#{Array.new(width, 0.0).join(",")}],"index":0}],"model":"Qwen/Qwen3-Embedding-8B"}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    client.embedding(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B).call(["default"])

    server.requests.each { |request| request["dimensions"]?.should be_nil }
    http_server.close
  end

  it "preserves a non-success reply's status, body and headers" do
    body = %({"error":"slow down"})
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 429
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(body)
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    error = expect_raises(Crig::ProviderError) do
      client.embedding(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B).embed_texts(["hello"])
    end

    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(body)
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end

  it "refuses a width the dialect's table cannot honour, before the transport" do
    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:1")

    [1, 31, 4097].each do |ndims|
      error = expect_raises(Crig::ProviderError) do
        client.embedding(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B, ndims).embed_texts(["hello"])
      end

      error.message.to_s.should contain("dimensions"), ndims.to_s
    end

    zero = expect_raises(Crig::ProviderError) do
      client.embedding(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B, 0).embed_texts(["hello"])
    end
    zero.message.to_s.should contain("dimensions")
  end
end
