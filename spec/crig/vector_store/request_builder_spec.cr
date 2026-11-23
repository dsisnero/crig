require "../../spec_helper"

# The vector-search request builder (upstream
# `vector_store::request::VectorSearchRequestBuilder`): `query` and `samples` are
# required. v0.44.0 dropped the backend-specific `additional_params` (#2683) —
# the field was dead, and its absence is pinned in `request_surface_spec.cr`.
private alias SearchRequest = Crig::VectorStore::VectorSearchRequest

describe Crig::VectorStore::VectorSearchRequestBuilder do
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
