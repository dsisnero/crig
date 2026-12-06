require "../../../spec_helper"

# Cohere's `/v1/embed` reply (upstream `providers/cohere/embeddings.rs`):
# `meta.api_version` and `meta.billed_units` always come back, `warnings` may be
# absent, and the billed units distinguish a counter the request did not bill
# from a counter of zero — an image embed bills `images`, never tokens.
private alias CohereEmbeddingReply = Crig::Providers::Cohere::EmbeddingResponse
private alias CohereBilledUnits = Crig::Providers::Cohere::BilledUnits

# One image embed's reply, verbatim in shape: no `warnings` key, and billed in
# images rather than tokens.
COHERE_IMAGE_EMBED_REPLY = %({"id":"reply-1","response_type":"embeddings_floats","embeddings":[[0.5,-0.25]],"texts":["a picture"],"meta":{"api_version":{"version":"2","is_deprecated":false},"billed_units":{"images":2}}})

describe "Cohere's embedding model identifiers" do
  it "names the published embedding models" do
    Crig::Providers::Cohere::EMBED_V4.should eq("embed-v4.0")
    Crig::Providers::Cohere::EMBED_ENGLISH_V3.should eq("embed-english-v3.0")
    Crig::Providers::Cohere::EMBED_ENGLISH_LIGHT_V3.should eq("embed-english-light-v3.0")
    Crig::Providers::Cohere::EMBED_MULTILINGUAL_V3.should eq("embed-multilingual-v3.0")
    Crig::Providers::Cohere::EMBED_MULTILINGUAL_LIGHT_V3.should eq("embed-multilingual-light-v3.0")
  end

  # upstream `embedding_dimensions_cover_every_live_embed_model`
  it "covers every live embed model's published width" do
    dimensions = ->(model : String) { Crig::Providers::Cohere.model_dimensions_from_identifier(model) }

    dimensions.call(Crig::Providers::Cohere::EMBED_V4).should eq(1536)
    dimensions.call(Crig::Providers::Cohere::EMBED_ENGLISH_V3).should eq(1024)
    dimensions.call(Crig::Providers::Cohere::EMBED_MULTILINGUAL_V3).should eq(1024)
    dimensions.call(Crig::Providers::Cohere::EMBED_ENGLISH_LIGHT_V3).should eq(384)
    dimensions.call(Crig::Providers::Cohere::EMBED_MULTILINGUAL_LIGHT_V3).should eq(384)
    dimensions.call("embed-unknown").should be_nil
  end
end

describe "Cohere's embedding reply" do
  it "reads the reply's identity, vectors, texts and metadata" do
    reply = CohereEmbeddingReply.from_json(COHERE_IMAGE_EMBED_REPLY)

    reply.id.should eq("reply-1")
    reply.response_type.should eq("embeddings_floats")
    reply.embeddings.should eq([[0.5, -0.25]])
    reply.texts.should eq(["a picture"])
    meta = reply.meta || raise "the reply states its metadata"
    meta.api_version.version.should eq("2")
    meta.api_version.is_deprecated.should eq(false)
    meta.api_version.is_experimental.should be_nil
  end

  # upstream `Meta`'s `#[serde(default)] warnings`: a reply that omits the key is
  # a normal reply, not a decode failure.
  it "reads a reply whose metadata carries no warnings" do
    reply = CohereEmbeddingReply.from_json(COHERE_IMAGE_EMBED_REPLY)

    (reply.meta || raise "the reply states its metadata").warnings.should be_empty
  end

  it "keeps a counter the request did not bill absent, and reads the image counter" do
    units = CohereBilledUnits.from_json(%({"images":2}))

    units.images.should eq(2)
    units.input_tokens.should be_nil
    units.output_tokens.should be_nil
    units.search_units.should eq(0)
    units.classifications.should eq(0)
  end

  it "maps the billed counters to a usage, totalling only what was billed" do
    input_only = CohereBilledUnits.from_json(%({"input_tokens":8})).to_usage
    input_only.input_tokens.should eq(8)
    input_only.output_tokens.should be_nil
    input_only.total_tokens.should eq(8)

    unbilled = CohereBilledUnits.from_json(%({})).to_usage
    unbilled.should eq(Crig::Completion::Usage.new)
  end

  # upstream's `Display` for the units: the token counters print zero when
  # absent, and images are named only when the request billed them.
  it "renders the counters a caller logs" do
    CohereBilledUnits.from_json(%({"input_tokens":3,"images":2})).to_s.should eq(
      "Input tokens: 3\nOutput tokens: 0\nSearch units: 0\nClassifications: 0\nImages: 2",
    )
    CohereBilledUnits.from_json(%({"input_tokens":3})).to_s.should eq(
      "Input tokens: 3\nOutput tokens: 0\nSearch units: 0\nClassifications: 0",
    )
  end
end
