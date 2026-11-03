require "../../spec_helper"

# Reranking on the v0.43 wires (upstream `operation::Rerank` and the OpenAI
# family's `Rerank` wire, #2538): the request names a query and the documents
# to order, the provider answers with a ranking, and the driver writes its own
# facts onto the response. The batch limit is the dialect's, and a dialect
# with no reranking endpoint refuses before a request is built.
private LLAMACPP_RERANK_REPLY = %({"model":"bge-reranker-v2-m3","object":"list",) +
                                %("usage":{"prompt_tokens":37,"total_tokens":37},) +
                                %("results":[{"index":2,"relevance_score":0.98},) +
                                %({"index":0,"relevance_score":0.41},) +
                                %({"index":1,"relevance_score":0.02}]})

private def llamacpp_rerank_wire(model : String = "bge-reranker-v2-m3") : Crig::Providers::OpenAI::Wire::Rerank
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP, "")
    .rerank(model)
end

private def openai_rerank_wire : Crig::Providers::OpenAI::Wire::Rerank
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
    .rerank("rerank-model")
end

private def rerank_request : Crig::Operation::RerankRequest
  Crig::Operation::RerankRequest.new(
    "What is a systems programming language?",
    ["A language with manual memory management.", "A colour.", "Rust."],
  )
end

private def rerank_body(encoded : Crig::Wire::Encoded) : JSON::Any
  JSON.parse(String.new(encoded.body.bytes || raise "bytes"))
end

private def rerank_frames(body : String) : Array(Crig::HttpClient::WireFrame)
  [Crig::HttpClient::WireFrame.text(body)]
end

describe Crig::Operation::Rerank do
  it "folds a recorded ranking in the provider's order" do
    response = Crig::Driver::Model.new(
      llamacpp_rerank_wire,
      WireSpecLocalTransport.new(
        rerank_frames(LLAMACPP_RERANK_REPLY),
        request_id: "req_rerank",
        document: JSON.parse(LLAMACPP_RERANK_REPLY),
        route: "/v1/rerank",
      ),
    ).call(rerank_request)

    # The provider's order is the answer: results are not re-sorted, and the
    # indices are the ones it named.
    response.results.map(&.index).should eq([2, 0, 1])
    response.results.map(&.relevance_score).should eq([0.98, 0.41, 0.02])
    response.model.should eq("bge-reranker-v2-m3")
    response.usage.input_tokens.should eq(37)
    response.usage.total_tokens.should eq(37)

    # The driver wrote its facts over what the decoder recorded.
    response.provider.should eq("llamacpp")
    response.provider_request_id.should eq("req_rerank")
    response.raw["object"].as_s.should eq("list")
  end

  it "accepts either score key and the document echo" do
    body = %({"results":[{"index":1,"score":0.5,"text":"a colour"},) +
           %({"index":0,"relevance_score":-1.25}]})

    response = Crig::Driver::Model.new(
      llamacpp_rerank_wire,
      WireSpecLocalTransport.new(rerank_frames(body)),
    ).call(rerank_request)

    response.results.map(&.index).should eq([1, 0])
    # Scores are provider-specific and may be negative or outside 0..1.
    response.results.map(&.relevance_score).should eq([0.5, -1.25])
    response.results.first.document.should eq("a colour")
    response.results.last.document.should be_nil
    response.model.should be_nil
    response.usage.is_reported?.should be_false
  end

  it "posts the query, the documents, the model and the cut the caller asked for" do
    wire = llamacpp_rerank_wire.with_top_n(2)
    encoded = wire.encode(rerank_request, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("POST")
    encoded.request.path.should eq("/v1/rerank")
    body = rerank_body(encoded)
    body["query"].as_s.should eq("What is a systems programming language?")
    body["documents"].as_a.map(&.as_s).should eq(rerank_request.documents)
    body["model"].as_s.should eq("bge-reranker-v2-m3")
    body["top_n"].as_i.should eq(2)

    # Without a cut the field is absent rather than null.
    rerank_body(llamacpp_rerank_wire.encode(rerank_request, Crig::Wire::Mode::Unary))["top_n"]?.should be_nil
  end

  it "declares the dialect's batch limit" do
    llamacpp_rerank_wire.describe.capabilities.max_documents.should eq(1024)
    # A dialect with no reranking endpoint claims no batch.
    openai_rerank_wire.describe.capabilities.max_documents.should eq(0)
  end

  it "refuses a dialect that offers no reranking endpoint" do
    error = expect_raises(Crig::Wire::RequestError) do
      openai_rerank_wire.encode(rerank_request, Crig::Wire::Mode::Unary)
    end

    error.message.not_nil!.should contain("openai offers no reranking endpoint")
  end

  it "keeps the request and the response shapes the consumer sees" do
    request = rerank_request
    request.query.should eq("What is a systems programming language?")
    request.documents.size.should eq(3)

    response = Crig::RerankResponse.new([Crig::RerankResult.new(0, 0.75)])
    response.results.first.relevance_score.should eq(0.75)
    response.results.first.document.should be_nil
    response.provider.should eq("")
    response.model.should be_nil
  end
end
