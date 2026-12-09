require "../../../spec_helper"

# Gemini's embedding widths (upstream `model_default_ndims` and
# `GeminiConfig::embedding`): the caller's width, else the model's published
# one, else 768. v0.44 hands out the wire model, so `Client#embedding` is the
# door and the wire states the width.
private alias GeminiWire = Crig::Providers::Gemini::Wire::Embeddings
private alias GEmbed = Crig::Providers::Gemini

describe "Gemini's embedding widths" do
  it "knows upstream default dimensionalities" do
    GeminiWire.default_ndims(GEmbed::EMBEDDING_001).should eq(3072)
    GeminiWire.default_ndims(GEmbed::EMBEDDING_004).should eq(768)
    GeminiWire.default_ndims("unknown-model").should be_nil
  end

  it "resolves the width through the client door" do
    client = GEmbed::Client.new("test-key")

    client.embedding(GEmbed::EMBEDDING_001).capabilities.ndims.should eq(3072)
    client.embedding(GEmbed::EMBEDDING_004).capabilities.ndims.should eq(768)
    # A model this build does not know falls back to the published width the
    # wire names.
    client.embedding("some-future-model").capabilities.ndims.should eq(768)
  end

  it "respects an explicit width" do
    client = GEmbed::Client.new("test-key")

    client.embedding(GEmbed::EMBEDDING_001, 256).capabilities.ndims.should eq(256)
  end
end
