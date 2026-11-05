require "../../../../spec_helper"

# VoyageAI's rerank wire (ported from `providers/voyageai/wire/tests.rs` and
# `providers/voyageai/tests.rs`, upstream #2538, #2582, #2546): the request
# carries the query, the documents, the model and the options the caller set;
# the reply keeps the provider's order and the indices it named; the batch
# limit is the wire's capability; and Voyage's 200-with-an-error-envelope is
# the provider's reply, not a decode failure.
private def voyage_rerank_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes.not_nil!
  JSON.parse(String.new(bytes))
end

private def voyage_rerank_server(
  status : Int32,
  body : String,
  requests : Channel(JSON::Any),
) : {HTTP::Server, String}
  http_server = HTTP::Server.new do |context|
    requests.send(JSON.parse(context.request.body.not_nil!.gets_to_end))
    context.response.status_code = status
    context.response.content_type = "application/json"
    context.response.print(body)
  end
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}/v1"}
end

private def voyage_rerank_request : Crig::Operation::RerankRequest
  Crig::Operation::RerankRequest.new("which is best?", ["worse", "better"])
end

describe "VoyageAI's rerank wire (upstream #2538)" do
  it "carries the query, the documents, the model and the options" do
    wire = Crig::Providers::VoyageAI::VoyageAiConfig.new("voyage-test-key")
      .rerank("rerank-2.5")
      .with_top_k(1)
      .with_return_documents(true)
      .with_truncation(false)

    encoded = wire.encode(voyage_rerank_request, Crig::Wire::Mode::Unary)

    voyage_rerank_body(encoded).should eq(JSON.parse(%({
      "query":"which is best?",
      "documents":["worse","better"],
      "model":"rerank-2.5",
      "top_k":1,
      "return_documents":true,
      "truncation":false
    })))
    encoded.request.method.should eq("POST")
    encoded.request.resource.should eq("/v1/rerank")
    encoded.request.headers["Authorization"]?.should eq("Bearer voyage-test-key")
    encoded.request.headers["Content-Type"]?.should eq("application/json")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
  end

  it "leaves unset options out of the request" do
    wire = Crig::Providers::VoyageAI::VoyageAiConfig.new("key").rerank("rerank-2.5")

    voyage_rerank_body(wire.encode(voyage_rerank_request, Crig::Wire::Mode::Unary)).should eq(
      JSON.parse(%({
        "query":"which is best?",
        "documents":["worse","better"],
        "model":"rerank-2.5",
        "return_documents":false
      })),
    )
  end

  it "declares the batch limit it will accept" do
    describe = Crig::Providers::VoyageAI::VoyageAiConfig.new("key")
      .rerank("rerank-2.5")
      .describe

    describe.name.should eq("voyageai")
    describe.model.should eq("rerank-2.5")
    describe.capabilities.max_documents.should eq(1000)
  end

  it "keeps the provider's order and the indices it named" do
    body = %({"object":"list","data":[{"relevance_score":0.9,"index":1},{"relevance_score":0.1,"index":0}],"model":"rerank-2.5","usage":{"total_tokens":26}})
    requests = Channel(JSON::Any).new(1)
    server, base_url = voyage_rerank_server(200, body, requests)
    begin
      model = Crig::Providers::VoyageAI::Client.new("key", base_url)
        .rerank_model(Crig::Providers::VoyageAI::RERANK_2_5)

      response = model.rerank("which is best?", ["worse", "better"])

      response.results.map { |result| {result.index, result.relevance_score} }.should eq([{1, 0.9}, {0, 0.1}])
      response.model.should eq("rerank-2.5")
      response.usage.input_tokens.should eq(26)
      response.usage.total_tokens.should eq(26)
      response.provider.should eq("voyageai")
    ensure
      server.close
    end
  end

  it "preserves a non-success reply's status and body" do
    body = %({"error":{"message":"boom"}})
    requests = Channel(JSON::Any).new(1)
    server, base_url = voyage_rerank_server(503, body, requests)
    begin
      error = expect_raises(Crig::ProviderError) do
        Crig::Providers::VoyageAI::Client.new("key", base_url)
          .rerank_model(Crig::Providers::VoyageAI::RERANK_2_5)
          .rerank("query", ["doc"])
      end

      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(body)
    ensure
      server.close
    end
  end

  it "reads a 200 error envelope as the provider's reply" do
    # Voyage can answer a 200 with an error envelope instead of a ranking.
    body = %({"message":"boom"})
    requests = Channel(JSON::Any).new(1)
    server, base_url = voyage_rerank_server(200, body, requests)
    begin
      error = expect_raises(Crig::ProviderError) do
        Crig::Providers::VoyageAI::Client.new("key", base_url)
          .rerank_model(Crig::Providers::VoyageAI::RERANK_2_5)
          .rerank("query", ["doc"])
      end

      error.kind.should eq(Crig::ErrorKind::ProviderResponse)
      # Byte-equal: a preserved reply is the provider's bytes.
      error.provider_response_body.should eq(body)
      error.provider_response_status.should eq(200)
    ensure
      server.close
    end
  end

  it "carries no key material when serialized" do
    config = Crig::Providers::VoyageAI::VoyageAiConfig.new("voyage-test-key")
    json = config.to_json

    json.includes?("voyage-test-key").should be_false
    json.includes?("[redacted]").should be_true
    config.inspect.includes?("voyage-test-key").should be_false

    reloaded = Crig::Providers::VoyageAI::VoyageAiConfig.from_json(json)
    reloaded.api_key.empty?.should be_true
    reloaded.base_url.should eq(config.base_url)

    # Neither wire a host may persist carries the credential either.
    wire = config.rerank("rerank-2.5")
    wire.to_json.includes?("voyage-test-key").should be_false
  end
end
