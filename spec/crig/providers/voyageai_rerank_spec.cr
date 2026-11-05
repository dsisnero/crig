require "../../spec_helper"

describe Crig::Providers::VoyageAI::RerankModel do
  it "posts configured rerank options and maps the provider response" do
    request_body = Channel(JSON::Any).new(1)
    server = HTTP::Server.new do |context|
      request_body.send(JSON.parse(context.request.body.not_nil!.gets_to_end))
      context.response.content_type = "application/json"
      context.response.print(%({"data":[{"index":1,"relevance_score":0.9,"document":"doc two"}],"model":"rerank-2.5","usage":{"total_tokens":7}}))
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }

    response = Crig::Providers::VoyageAI::Client.new("key", "http://127.0.0.1:#{address.port}/v1")
      .rerank_model(Crig::Providers::VoyageAI::RERANK_2_5)
      .top_k(1)
      .return_documents(true)
      .truncation(false)
      .rerank("query", ["doc one", "doc two"])

    response.model.should eq("rerank-2.5")
    response.results.first.index.should eq(1)
    response.results.first.document.should eq("doc two")
    response.usage.input_tokens.should eq(7)
    request_body.receive.should eq(JSON.parse(%({"query":"query","documents":["doc one","doc two"],"model":"rerank-2.5","top_k":1,"return_documents":true,"truncation":false})))
    server.close
  end

  it "preserves non-success provider responses" do
    body = %({"error":{"message":"boom"}})
    server = HTTP::Server.new do |context|
      context.response.status_code = 503
      context.response.content_type = "application/json"
      context.response.print(body)
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }

    error = expect_raises(Crig::ProviderError) do
      Crig::Providers::VoyageAI::Client.new("key", "http://127.0.0.1:#{address.port}/v1")
        .rerank_model(Crig::Providers::VoyageAI::RERANK_2_5)
        .rerank("query", ["doc"])
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq(body)
    server.close
  end
end
