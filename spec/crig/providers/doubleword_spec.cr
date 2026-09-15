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

  it "builds a completion request with the shared openai-compatible shape" do
    client = Crig::Providers::Doubleword::Client.new("dummy-key")
    model = client.completion_model(Crig::Providers::Doubleword::QWEN3_5_9B)
    request = Crig::Completion::Request::CompletionRequestBuilder.new("Hello world!").build

    payload = Crig::Providers::Doubleword::DoublewordCompletionRequest.from_request(Crig::Providers::Doubleword::QWEN3_5_9B, request)
    json = JSON.parse(payload.to_json)

    json["model"].as_s.should eq("Qwen/Qwen3.5-9B")
    json["messages"][0]["role"].as_s.should eq("user")
    json["messages"][0]["content"].as_s.should eq("Hello world!")
    json["stream"].as_bool.should be_false
  end

  it "serializes tools into the completion request" do
    client = Crig::Providers::Doubleword::Client.new("dummy-key")
    request = Crig::Completion::Request::CompletionRequestBuilder.new("Use a tool.")
      .tool(Crig::Completion::ToolDefinition.new("alpha", "Alpha tool", JSON.parse(%({"type":"object","properties":{},"required":[]}))))
      .build

    payload = Crig::Providers::Doubleword::DoublewordCompletionRequest.from_request(Crig::Providers::Doubleword::QWEN3_5_9B, request)
    json = JSON.parse(payload.to_json)

    json["tools"][0]["type"].as_s.should eq("function")
    json["tools"][0]["function"]["name"].as_s.should eq("alpha")
  end

  it "posts embeddings requests and parses embeddings" do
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
    model = client.embedding_model(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B)

    embeddings = model.embed_texts(["hello"])

    embeddings.first.document.should eq("hello")
    embeddings.first.vec.should eq([0.1, 0.2])
    posted = server.requests.first
    posted["model"].as_s.should eq("Qwen/Qwen3-Embedding-8B")
    posted["input"][0].as_s.should eq("hello")

    http_server.close
  end

  it "uses Doubleword's native embedding width without sending it on the wire" do
    server = FakeOpenAIEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"object":"list","data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],"model":"Qwen/Qwen3-Embedding-8B"}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    default_model = client.embedding_model(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B)
    default_model.ndims.should eq(4096)
    default_model.embed_texts(["default"])
    client.embedding_model_with_ndims(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B, 4096).embed_texts(["native"])

    server.requests.each { |request| request["dimensions"]?.should be_nil }
    http_server.close
  end

  it "preserves non-success embedding headers through the shared transport helper" do
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 429
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(%({"error":"slow down"}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B).embed_texts(["hello"])
    end

    error.kind.http_error?.should be_true
    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"error":"slow down"}))
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end

  it "validates documented Doubleword embedding dimensions before sending" do
    client = Crig::Providers::Doubleword::Client.new("test-key")

    [0, 1, 31, 4097].each do |ndims|
      error = expect_raises(Crig::Embeddings::EmbeddingError) do
        client.embedding_model_with_ndims(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B, ndims).embed_texts(["hello"])
      end

      error.kind.should eq(Crig::Embeddings::EmbeddingError::Kind::InvalidParameterValue)
      error.provider.should eq("doubleword")
      error.parameter.should eq("dimensions")
    end

    client.embedding_model("Qwen/Qwen4-Embedding-Unreleased").ndims.should eq(0)
    unknown_zero = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model_with_ndims("Qwen/Qwen4-Embedding-Unreleased", 0).embed_texts(["hello"])
    end
    unknown_zero.kind.should eq(Crig::Embeddings::EmbeddingError::Kind::InvalidParameterValue)
  end

  it "sends supported and unknown-model embedding dimensions unchanged" do
    server = FakeOpenAIEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"object":"list","data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],"model":"model"}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }
    client = Crig::Providers::Doubleword::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")

    [32, 64, 512, 1024, 4095].each do |ndims|
      client.embedding_model_with_ndims(Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B, ndims).embed_texts(["known"])
    end
    client.embedding_model_with_ndims("Qwen/Qwen4-Embedding-Unreleased", 8192).embed_texts(["unknown"])

    server.requests.map { |request| request["dimensions"].as_i }.should eq([32, 64, 512, 1024, 4095, 8192])
    http_server.close
  end
end
