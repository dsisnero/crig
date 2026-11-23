require "../../spec_helper"

# v0.44.0 tightened the vector-search request's surface (#2683): the dead
# `additional_params` is gone from the request, its builder and its wire form,
# and a backend's sample ceiling is a typed request error rather than a builder
# string.
private alias SearchRequest = Crig::VectorStore::VectorSearchRequest

describe "VectorSearchRequest's v0.44 surface" do
  it "carries no backend-specific parameters, in the builder or on the wire" do
    builder = SearchRequest(Crig::VectorStore::Filter(JSON::Any)).builder.query("hi").samples(3_u64)
    builder.responds_to?(:additional_params).should be_false

    request = builder.build
    request.responds_to?(:additional_params).should be_false

    body = JSON.parse(request.to_json).as_h
    body.has_key?("additional_params").should be_false
    body["query"].as_s.should eq("hi")
    body["samples"].as_i.should eq(3)

    # A pre-v0.44 recording that still carried the key reads back without it.
    legacy = %({"query":"hi","samples":3,"threshold":null,"additional_params":{"nprobe":8},"filter":null})
    SearchRequest(Crig::VectorStore::Filter(JSON::Any)).from_json_value(JSON.parse(legacy)).samples.should eq(3)
  end

  it "reports a backend's sample ceiling as a typed request error" do
    error = Crig::VectorStore::VectorStoreError.samples_out_of_range(
      requested: UInt64::MAX,
      max: Int64::MAX.to_u64,
    )

    error.kind.should eq(Crig::VectorStore::VectorStoreError::Kind::SamplesOutOfRange)
    error.message.should eq(
      "Requested 18446744073709551615 samples, but this vector store returns at most 9223372036854775807",
    )

    report = error.report
    report.kind.should eq(Crig::ErrorKind::Request)
    report.retryable.should be_false
    report.http_status.should be_nil
  end
end
