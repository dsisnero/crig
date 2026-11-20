require "../../spec_helper"

# A reranking model as a handler (upstream `serve::adapters::ModelAdapter<
# Rerank>`, #2538): the effect's query and documents are the operation's request,
# and the ranking is the answer.
private alias ServeRerankAdapter = Crig::Serve::RerankModelAdapter
private alias ServeDispatch = Crig::Serve::Dispatch
private alias ServeId = Crig::Effect::EffectId
private alias ServeKind = Crig::Effect::EffectKind

private def rerank_reply_body : Bytes
  (%({"results":[{"index":1,"relevance_score":0.9},) +
    %({"index":0,"relevance_score":0.1}],"usage":{"total_tokens":5}})).to_slice
end

private def rerank_model(client : HttpTransportSpecClient)
  Crig::Driver::Model.new(
    Crig::Providers::OpenAI::OpenAIConfig.with_key(
      Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP,
      "test-key",
    ).rerank("bge-reranker-v2-m3"),
    Crig::Driver::HttpTransport.new(client),
  ).erase
end

private def rerank_dispatch : ServeDispatch
  ServeDispatch.new(ServeId.from_raw(1_u64), false)
end

describe Crig::Serve::RerankModelAdapter do
  it "advertises a reranking model" do
    client = HttpTransportSpecClient.new(body: rerank_reply_body)
    model = rerank_model(client)
    adapter = ServeRerankAdapter.new("bge-reranker-v2-m3", model)

    descriptor = adapter.descriptor
    descriptor.key.as_str.should eq("rerank:bge-reranker-v2-m3")
    descriptor.family.kind.rerank?.should be_true
    descriptor.family.model.should eq("bge-reranker-v2-m3")
    descriptor.family.max_documents.should eq(model.capabilities.max_documents)
  end

  it "orders the documents an effect carries" do
    adapter = ServeRerankAdapter.new(
      "bge-reranker-v2-m3",
      rerank_model(HttpTransportSpecClient.new(body: rerank_reply_body)),
    )

    reply = adapter.serve(
      ServeKind.rerank(Crig::Effect::RerankRequest.new("which is best?", ["worse", "better"])),
      rerank_dispatch,
    )

    answer = reply.into_outcome.as(Crig::Effect::Outcome)
    answer.kind.reranked?.should be_true
    response = answer.reranked
    raise "expected a reranked answer" unless response
    response.results.map(&.index).should eq([1, 0])
    response.results.first.relevance_score.should eq(0.9)
  end

  it "refuses an effect of another family" do
    adapter = ServeRerankAdapter.new(
      "bge-reranker-v2-m3",
      rerank_model(HttpTransportSpecClient.new(body: rerank_reply_body)),
    )

    reply = adapter.serve(ServeKind.custom("other", JSON.parse(%(null))), rerank_dispatch)

    report = reply.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a rerank handler cannot serve a `other` effect")
  end
end
