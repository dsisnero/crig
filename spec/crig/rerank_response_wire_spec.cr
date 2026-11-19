require "../spec_helper"

# A rerank reply's wire form (upstream `rerank::RerankResponse`, #2538). It is the
# bus's `Outcome::Reranked` payload, and the port's type carried a `raw` and a
# stamp but no serialization — so the shape lands here, with upstream's field
# set: `model` written even when absent, the two request ids and a null `raw`
# omitted, and the usage reporting only the counters the provider sent.
private alias RerankResponse = Crig::RerankResponse

private def rerank_reply : RerankResponse
  RerankResponse.new(
    [
      Crig::RerankResult.new(0, 0.9, "first"),
      Crig::RerankResult.new(1, 0.1, "second"),
    ],
    usage: Crig::Completion::Usage.new(input_tokens: 12, total_tokens: 12),
    provider: "voyageai",
    response_id: "reply-1",
  )
end

describe "a rerank reply's wire form" do
  it "writes its results, model, usage and provider" do
    value = JSON.parse(rerank_reply.to_json)

    value["results"].as_a.size.should eq(2)
    value["results"].as_a[0]["index"].as_i64.should eq(0)
    value["results"].as_a[0]["relevance_score"].as_f.should eq(0.9)
    value["results"].as_a[0]["document"].as_s.should eq("first")
    value["provider"].as_s.should eq("voyageai")
    value["model"].raw.should be_nil
    value.as_h.has_key?("model").should be_true
    value["response_id"].as_s.should eq("reply-1")
    value.as_h.has_key?("provider_request_id").should be_false
    value.as_h.has_key?("raw").should be_false
    value["usage"]["input_tokens"].as_i64.should eq(12)
  end

  it "reads that shape back" do
    parsed = RerankResponse.from_json(rerank_reply.to_json)

    parsed.results.size.should eq(2)
    parsed.results.first.relevance_score.should eq(0.9)
    parsed.results.first.document.should eq("first")
    parsed.usage.input_tokens.should eq(12)
    parsed.provider.should eq("voyageai")
    parsed.model.should be_nil
    parsed.response_id.should eq("reply-1")
  end

  it "keeps the provider's raw payload when one was attached" do
    reply = rerank_reply
    reply.raw = JSON.parse(%({"model":"rerank-2.5"}))

    JSON.parse(reply.to_json)["raw"]["model"].as_s.should eq("rerank-2.5")
    RerankResponse.from_json(reply.to_json).raw["model"].as_s.should eq("rerank-2.5")
  end
end
