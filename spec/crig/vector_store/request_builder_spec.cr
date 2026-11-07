require "../../spec_helper"

# The vector-search request builder (upstream
# `vector_store::request::VectorSearchRequestBuilder`, #2561): `query` and
# `samples` are required, and `additional_params` takes any JSON value — the
# backend decides what it means, so the builder never validates it.
private alias SearchRequest = Crig::VectorStore::VectorSearchRequest

describe Crig::VectorStore::VectorSearchRequestBuilder do
  it "accepts any JSON value as additional params" do
    [
      JSON.parse(%({"limit":5})),
      JSON.parse(%([1, 2, 3])),
      JSON.parse(%("tight")),
      JSON.parse("7"),
      JSON.parse("null"),
    ].each do |params|
      request = SearchRequest(Crig::VectorStore::Filter(JSON::Any)).builder
        .query("q")
        .samples(3)
        .additional_params(params)
        .build

      request.additional_params.should eq(params)
    end
  end

  it "requires a query and a sample count" do
    expect_raises(Crig::BuilderError, /query/) do
      SearchRequest(Crig::VectorStore::Filter(JSON::Any)).builder.samples(3).build
    end

    expect_raises(Crig::BuilderError, /samples/) do
      SearchRequest(Crig::VectorStore::Filter(JSON::Any)).builder.query("q").build
    end
  end

  it "carries the threshold and filter it was given" do
    filter = Crig::VectorStore::Filter(JSON::Any).eq("topic", JSON.parse(%("crystal")))
    request = SearchRequest(Crig::VectorStore::Filter(JSON::Any)).builder
      .query("q")
      .samples(4)
      .threshold(0.25)
      .filter(filter)
      .build

    request.query.should eq("q")
    request.samples.should eq(4)
    request.threshold.should eq(0.25)
    request.filter.should eq(filter)
  end
end
