require "../../spec_helper"

# A retrieval request (upstream `effect::RetrieveQuery`, #2538): tagged `query`
# with the search under `req`, whichever answer the caller wants back.
private alias RetrieveQuery = Crig::Effect::RetrieveQuery
private alias SearchRequest = Crig::VectorStore::VectorSearchRequest(Crig::VectorStore::Filter(JSON::Any))

private def a_search : SearchRequest
  SearchRequest.new("query text", 3_u64, filter: Crig::VectorStore::Filter(JSON::Any).eq("category", JSON.parse(%("fruit"))))
end

describe "a retrieval request" do
  it "names the answer it wants and carries the search under req" do
    RetrieveQuery.top_n(a_search).to_json.should eq(
      %({"query":"top_n","req":{"query":"query text","samples":3,"threshold":null,) +
      %("additional_params":null,"filter":{"eq":["category","fruit"]}}}),
    )

    RetrieveQuery.top_n_ids(a_search).to_json.should eq(
      %({"query":"top_n_ids","req":{"query":"query text","samples":3,"threshold":null,) +
      %("additional_params":null,"filter":{"eq":["category","fruit"]}}}),
    )
  end

  it "reads both forms back" do
    top_n = RetrieveQuery.from_json(
      %({"query":"top_n","req":{"query":"query text","samples":3,"threshold":null,) +
      %("additional_params":null,"filter":null}}),
    )
    top_n.top_n?.should be_true
    top_n.top_n_ids?.should be_false
    top_n.request.query.should eq("query text")
    top_n.request.samples.should eq(3_u64)
    top_n.request.filter.should be_nil

    ids = RetrieveQuery.from_json(
      %({"query":"top_n_ids","req":{"query":"q","samples":1,"threshold":null,) +
      %("additional_params":null,"filter":null}}),
    )
    ids.top_n_ids?.should be_true
    ids.request.to_json.should eq(
      %({"query":"q","samples":1,"threshold":null,"additional_params":null,"filter":null}),
    )
  end

  it "refuses a tag it does not know, and one without its search" do
    expect_raises(Exception) do
      RetrieveQuery.from_json(%({"query":"all_of_them","req":{}}))
    end

    expect_raises(Exception) do
      RetrieveQuery.from_json(%({"query":"top_n"}))
    end
  end
end
