require "../../spec_helper"
describe Crig::Providers::OpenRouter::Client do
  it "supports rust-shaped client initialization" do
    client = Crig::Providers::OpenRouter::Client.new("dummy-key")
    builder_client = Crig::Providers::OpenRouter::Client.builder
      .api_key("dummy-key")
      .build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
  end

  it "retains app identity and at most two marketplace categories" do
    client = Crig::Providers::OpenRouter::Client.builder
      .api_key("dummy-key")
      .with_app_identity("My App", "https://myapp.example.com")
      .with_app_categories(["cli-agent", "ide-extension", "chat"])
      .build

    client.app_title.should eq("My App")
    client.app_url.should eq("https://myapp.example.com")
    client.app_categories.should eq(["cli-agent", "ide-extension"])

    plain = Crig::Providers::OpenRouter::Client.builder.api_key("dummy-key").with_app_categories([] of String).build
    plain.app_title.should be_nil
    plain.app_url.should be_nil
    plain.app_categories.should eq([] of String)
  end
end

# OpenRouter's embedding door (upstream `OpenAI::embedding` on the gateway's
# dialect) hands out the shared wire model; the width, encoding format and user
# are the wire's own fields.
describe "OpenRouter's embedding door" do
  it "posts the wire's request with dimensions, encoding format and user" do
    server = FakeOpenRouterEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1,0.2],"index":0}],
          "model":"openrouter/embed",
          "usage":{"prompt_tokens":2,"completion_tokens":0,"total_tokens":2}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    wire = client.config.embedding("openrouter/embed", 2)
      .with_encoding_format(Crig::Providers::OpenAI::EncodingFormat::Float)
      .with_user("user-1")
    model = Crig::Driver::Model.new(
      wire,
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(client.base_url))),
    )

    response = model.call(["hello"])

    response.embeddings.first.document.should eq("hello")
    response.embeddings.first.vec.should eq([0.1, 0.2])
    posted = server.requests.first
    posted["model"].as_s.should eq("openrouter/embed")
    posted["dimensions"].as_i.should eq(2)
    posted["encoding_format"].as_s.should eq("float")
    posted["user"].as_s.should eq("user-1")

    http_server.close
  end

  it "surfaces provider-reported usage from the reply" do
    server = FakeOpenRouterEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1],"index":0}],
          "model":"openrouter/embed",
          "usage":{"prompt_tokens":2,"completion_tokens":0,"total_tokens":2}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    response = client.embedding("openrouter/embed").call(["hello"])

    response.embeddings.size.should eq(1)
    response.usage.total_tokens.should eq(2)
    response.usage.input_tokens.should eq(2)

    http_server.close
  end

  it "returns unreported usage when the provider omits it" do
    server = FakeOpenRouterEmbeddingServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({
          "object":"list",
          "data":[{"object":"embedding","embedding":[0.1],"index":0}],
          "model":"openrouter/embed"
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenRouter::Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
    response = client.embedding("openrouter/embed").call(["hello"])

    response.usage.is_reported?.should be_false

    http_server.close
  end
end
