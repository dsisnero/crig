require "../../spec_helper"

# The vector-search request builder (upstream
# `vector_store::request::VectorSearchRequestBuilder`): `query` and `samples` are
# required. v0.44.0 carries which ones are set in the builder's type (the
# `Missing`/`Provided` typestate), so a request cannot be built from an
# incomplete one and `BuilderError` — the only runtime failure the builder had —
# is gone (#2683). The absent `additional_params` is pinned in
# `request_surface_spec.cr`.
private alias SearchRequest = Crig::VectorStore::VectorSearchRequest
private alias SearchBuilder = Crig::VectorStore::VectorSearchRequestBuilder
private alias SearchFilter = Crig::VectorStore::Filter(JSON::Any)

describe "the vector-search request builder" do
  it "carries the threshold and filter it was given" do
    filter = SearchFilter.eq("topic", JSON.parse(%("crystal")))
    request = SearchRequest(SearchFilter).builder
      .query("q")
      .samples(4)
      .threshold(0.25)
      .filter(filter)
      .build

    request.query.should eq("q")
    request.samples.should eq(4_u64)
    request.threshold.should eq(0.25)
    request.filter.should eq(filter)
  end

  # Upstream's typestate: each setter answers a builder whose type records what
  # is set, and `build` exists only on the complete one. Crystal states that as
  # a compile-time gate — an incomplete `.build` does not compile — so the cell
  # pins the states the setters answer.
  it "records which required fields are set in its type" do
    empty = SearchRequest(SearchFilter).builder

    typeof(empty).should eq(SearchBuilder(SearchFilter, Crig::Markers::Missing, Crig::Markers::Missing))
    typeof(empty.query("q")).should eq(
      SearchBuilder(SearchFilter, Crig::Markers::Provided(String), Crig::Markers::Missing),
    )
    typeof(empty.samples(3)).should eq(
      SearchBuilder(SearchFilter, Crig::Markers::Missing, Crig::Markers::Provided(UInt64)),
    )
    typeof(empty.samples(3).query("q")).should eq(
      SearchBuilder(SearchFilter, Crig::Markers::Provided(String), Crig::Markers::Provided(UInt64)),
    )

    # Only the complete state has `build`, and it answers the request.
    complete = empty.samples(3).query("q")
    complete.build.samples.should eq(3_u64)
  end
end
