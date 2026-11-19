require "../../../spec_helper"

# Voyage AI's embedding reply and model identifiers (upstream
# `providers/voyageai.rs`): `usage` carries one counter, `total_tokens` — every
# token of an embedding is input — and each published model identifier knows its
# width.
private alias VoyageUsage = Crig::Providers::VoyageAI::Usage
private alias VoyageEmbeddingResponse = Crig::Providers::VoyageAI::EmbeddingResponse

# The reply Voyage's `/v1/embeddings` route documents, verbatim.
VOYAGEAI_LEGACY_EMBED_REPLY = %({"object":"list","data":[{"object":"embedding","embedding":[0.5,-0.25],"index":0}],"model":"voyage-3.5","usage":{"total_tokens":8}})

describe "VoyageAI's embedding reply" do
  it "reads the usage a Voyage reply actually sends" do
    usage = VoyageUsage.from_json(%({"total_tokens":8}))

    usage.total_tokens.should eq(8)
  end

  it "decodes a documented embedding reply" do
    reply = VoyageEmbeddingResponse.from_json(VOYAGEAI_LEGACY_EMBED_REPLY)

    reply.object.should eq("list")
    reply.model.should eq("voyage-3.5")
    reply.data.size.should eq(1)
    reply.data.first.object.should eq("embedding")
    reply.data.first.embedding.should eq([0.5, -0.25])
    reply.data.first.index.should eq(0)
    reply.usage.total_tokens.should eq(8)
  end
end

describe "VoyageAI's model identifiers" do
  it "names the published embedding models" do
    {
      Crig::Providers::VoyageAI::VOYAGE_3_LARGE   => "voyage-3-large",
      Crig::Providers::VoyageAI::VOYAGE_3_5       => "voyage-3.5",
      Crig::Providers::VoyageAI::VOYAGE_3_5_LITE  => "voyage.3-5.lite",
      Crig::Providers::VoyageAI::VOYAGE_CODE_3    => "voyage-code-3",
      Crig::Providers::VoyageAI::VOYAGE_FINANCE_2 => "voyage-finance-2",
      Crig::Providers::VoyageAI::VOYAGE_LAW_2     => "voyage-law-2",
      Crig::Providers::VoyageAI::VOYAGE_CODE_2    => "voyage-code-2",
    }.each do |constant, identifier|
      constant.should eq(identifier)
    end
  end

  it "reports each model's width, and no width for a model it does not know" do
    Crig::Providers::VoyageAI.model_dimensions_from_identifier(
      Crig::Providers::VoyageAI::VOYAGE_3_LARGE
    ).should eq(1024)
    Crig::Providers::VoyageAI.model_dimensions_from_identifier(
      Crig::Providers::VoyageAI::VOYAGE_3_5_LITE
    ).should eq(1024)
    Crig::Providers::VoyageAI.model_dimensions_from_identifier(
      Crig::Providers::VoyageAI::VOYAGE_CODE_2
    ).should eq(1536)
    {
      Crig::Providers::VoyageAI::VOYAGE_3_5,
      Crig::Providers::VoyageAI::VOYAGE_CODE_3,
      Crig::Providers::VoyageAI::VOYAGE_FINANCE_2,
      Crig::Providers::VoyageAI::VOYAGE_LAW_2,
    }.each do |identifier|
      Crig::Providers::VoyageAI.model_dimensions_from_identifier(identifier).should eq(1024)
    end
    Crig::Providers::VoyageAI.model_dimensions_from_identifier("not-a-voyage-model").should be_nil
  end
end
