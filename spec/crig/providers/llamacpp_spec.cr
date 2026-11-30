require "../../spec_helper"

private alias LlamaProvider = Crig::Providers::LlamaCpp
private alias LlamaConfig = Crig::Providers::OpenAI::OpenAIConfig
private alias LlamaDialect = Crig::Providers::OpenAI::Wire::Dialects

describe LlamaProvider do
  it "returns the shared configured client and pinned conventional model identifier" do
    client = LlamaProvider.new("")
    client.should be_a(Crig::Providers::OpenAI::CompletionsClient)
    client.config.dialect.should eq(LlamaDialect::LLAMACPP)
    client.base_url.should eq("http://localhost:8080/v1")
    LlamaProvider::PROVIDER_NAME.should eq("llamacpp")
    LlamaProvider::LLAMA_CPP.should eq("LLaMA_CPP")
    client.completion(LlamaProvider::LLAMA_CPP).wire.describe.name.should eq("llamacpp")
    client.embedding("model").max_documents.should eq(1024)
  end

  it "matches pinned environment requirements and accepts an explicitly empty key" do
    previous = {} of String => String?
    %w[LLAMACPP_API_KEY LLAMACPP_API_BASE_URL].each { |name| previous[name] = ENV[name]? }
    begin
      ENV.delete("LLAMACPP_API_KEY")
      ENV.delete("LLAMACPP_API_BASE_URL")
      expect_raises(Crig::Client::ProviderClientError) { LlamaProvider.from_env }
      ENV["LLAMACPP_API_KEY"] = ""
      LlamaProvider.from_env.base_url.should eq("http://localhost:8080/v1")
      ENV["LLAMACPP_API_BASE_URL"] = "http://proxy.invalid/v1"
      ENV["LLAMACPP_API_KEY"] = "server-key"
      client = LlamaProvider.from_env
      client.base_url.should eq("http://proxy.invalid/v1")
      client.config.api_key.expose.should eq("server-key")
      client.config.verify_uri.should eq("http://proxy.invalid/props")
    ensure
      previous.each do |name, value|
        if value
          ENV[name] = value
        else
          ENV.delete(name)
        end
      end
    end
  end

  it "posts native chat completions and keeps timings in raw replies" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"id":"chatcmpl-1","object":"chat.completion","model":"LLaMA_CPP","choices":[{"index":0,"message":{"role":"assistant","content":"hello from llama.cpp"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":3,"total_tokens":5},"timings":{"cache_n":0,"prompt_n":2,"prompt_ms":10.0,"predicted_n":3,"predicted_ms":20.0,"predicted_per_second":150.0}}),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }
    client = LlamaConfig.with_key(LlamaDialect::LLAMACPP, "").with_base_url("http://127.0.0.1:#{address.port}/v1").client
    response = client.completion(LlamaProvider::LLAMA_CPP).call(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    response.choice.first.text.try(&.text).should eq("hello from llama.cpp")
    response.origin.provider.should eq("llamacpp")
    response.raw_response["timings"]["predicted_per_second"].as_f.should eq(150.0)
    server.requests.first["model"].as_s.should eq(LlamaProvider::LLAMA_CPP)
    http_server.close
  end

  it "routes listing verification embeddings and reranking through the same unauthenticated client" do
    seen = [] of {String, Bool, JSON::Any?}
    http_server = HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end)
      seen << {context.request.path, context.request.headers.has_key?("Authorization"), body.try { |text| JSON.parse(text) unless text.empty? }}
      context.response.content_type = "application/json"
      case context.request.path
      when "/v1/models"
        context.response.print(%({"data":[{"id":"model.gguf"}]}))
      when "/props"
        context.response.print(%({"n_slots":1}))
      when "/v1/embeddings"
        context.response.print(%({"object":"list","model":"embed","data":[{"index":0,"object":"embedding","embedding":[0.1,0.2]}],"usage":{"prompt_tokens":2,"total_tokens":2}}))
      when "/v1/rerank"
        context.response.print(%({"model":"rank","results":[{"index":1,"relevance_score":0.9},{"index":0,"relevance_score":0.2}],"usage":{"prompt_tokens":2,"total_tokens":2}}))
      else
        context.response.status_code = 404
        context.response.print(%({"error":"wrong route"}))
      end
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }
    client = LlamaConfig.with_key(LlamaDialect::LLAMACPP, "").with_base_url("http://127.0.0.1:#{address.port}/v1").client
    client.list_models.data.map(&.id).should eq(["model.gguf"])
    client.verify.should be_nil
    embedding = client.embedding("embed", 2)
    embedding.ndims.should eq(2)
    embedding.embed_text("hi").vec.should eq([0.1, 0.2])
    ranked = client.rerank("rank").call(Crig::Operation::RerankRequest.new("q", ["a", "b"]))
    ranked.results.map(&.index).should eq([1, 0])
    ranked.provider.should eq("llamacpp")
    seen.map(&.[0]).should eq(["/v1/models", "/props", "/v1/embeddings", "/v1/rerank"])
    seen.each { |request| request[1].should be_false }
    params = seen[2][2] || raise "embedding body"
    params["model"].as_s.should eq("embed")
    params.as_h.has_key?("dimensions").should be_false
    http_server.close
  end
end
