require "../../spec_helper"

# The vector-search request's wire form (upstream `vector_store::request.rs`,
# #2538). Both types derive serde upstream: the request writes every field, null
# where absent, and a filter is **externally tagged with tuple variants** —
# `{"eq": ["key", value]}`, `{"and": [lhs, rhs]}` — which is the shape the
# in-memory store's argument document reads too.
private alias SearchFilter = Crig::VectorStore::Filter(JSON::Any)
private alias SearchRequest = Crig::VectorStore::VectorSearchRequest(Crig::VectorStore::Filter(JSON::Any))

private def categorised : SearchFilter
  SearchFilter.eq("category", JSON.parse(%("fruit")))
end

describe "a vector-store filter's wire form" do
  it "writes each leaf as its tag beside the key and value" do
    categorised.to_json.should eq(%({"eq":["category","fruit"]}))
    SearchFilter.gt("price", JSON.parse("5")).to_json.should eq(%({"gt":["price",5]}))
    SearchFilter.lt("price", JSON.parse("20")).to_json.should eq(%({"lt":["price",20]}))
  end

  it "writes a composition as its tag beside both sides" do
    composed = categorised.and_(SearchFilter.gt("price", JSON.parse("5")))

    composed.to_json.should eq(
      %({"and":[{"eq":["category","fruit"]},{"gt":["price",5]}]}),
    )
    categorised.or_(SearchFilter.lt("price", JSON.parse("50"))).to_json.should eq(
      %({"or":[{"eq":["category","fruit"]},{"lt":["price",50]}]}),
    )
  end

  it "reads every form back, keeping the leaf that evaluates" do
    restored = SearchFilter.from_json(%({"eq":["category","fruit"]}))
    restored.kind.eq?.should be_true
    restored.key.should eq("category")
    restored.to_json.should eq(%({"eq":["category","fruit"]}))

    nested = SearchFilter.from_json(
      %({"and":[{"eq":["category","fruit"]},{"gt":["price",5]}]}),
    )
    nested.kind.and?.should be_true
    nested.to_json.should eq(
      %({"and":[{"eq":["category","fruit"]},{"gt":["price",5]}]}),
    )
    # The restored filter still evaluates against a document.
    nested.satisfies(JSON.parse(%({"category":"fruit","price":9}))).should be_true
    nested.satisfies(JSON.parse(%({"category":"fruit","price":1}))).should be_false
  end

  it "refuses a tag it does not know" do
    expect_raises(Exception) do
      SearchFilter.from_json(%({"near":["category","fruit"]}))
    end
  end
end

describe "a vector-search request's wire form" do
  it "writes every field, null where absent" do
    SearchRequest.new("query text", 3_u64).to_json.should eq(
      %({"query":"query text","samples":3,"threshold":null,) +
      %("additional_params":null,"filter":null}),
    )
  end

  it "writes a threshold, additional params and a filter when it carries them" do
    request = SearchRequest.new(
      "query text",
      3_u64,
      threshold: 0.5,
      additional_params: JSON.parse(%({"alpha":1})),
      filter: categorised,
    )

    request.to_json.should eq(
      %({"query":"query text","samples":3,"threshold":0.5,) +
      %("additional_params":{"alpha":1},"filter":{"eq":["category","fruit"]}}),
    )
  end

  it "reads a request back with its filter" do
    request = SearchRequest.from_json(
      %({"query":"query text","samples":3,"threshold":0.5,) +
      %("additional_params":{"alpha":1},"filter":{"eq":["category","fruit"]}}),
    )

    request.query.should eq("query text")
    request.samples.should eq(3_u64)
    request.threshold.should eq(0.5)
    request.additional_params.should eq(JSON.parse(%({"alpha":1})))
    request.filter.try(&.key).should eq("category")
    request.to_json.should eq(
      %({"query":"query text","samples":3,"threshold":0.5,) +
      %("additional_params":{"alpha":1},"filter":{"eq":["category","fruit"]}}),
    )
  end
end
