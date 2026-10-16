require "../../../spec_helper"

# Ported from `providers/openai/embedding/tests.rs`
# `public_openai_embedding_response_requires_usage` (upstream #2613).
describe "OpenAI embedding response strictness (v0.43)" do
  it "requires usage on the public response and tolerates it on the compatible shape" do
    body = %({
      "object": "list",
      "model": "text-embedding-3-small",
      "data": [{ "object": "embedding", "index": 0, "embedding": [0.1] }]
    })

    expect_raises(JSON::SerializableError) do
      Crig::Providers::OpenAI::EmbeddingResponse.from_json(body)
    end

    compatible = Crig::Providers::OpenAI::CompatibleEmbeddingResponse.from_json(body)
    compatible.usage.should be_nil
    compatible.object.should eq("list")
    compatible.model.should eq("text-embedding-3-small")
    compatible.data.size.should eq(1)
  end
end
