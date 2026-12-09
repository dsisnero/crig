require "../../spec_helper"

# The bus's embedding answer (upstream `effect::EmbedOutputs`, #2538) and the
# reply it carries. One reply type answers both modalities (v0.44 retired the
# separate image reply), and it had no wire form in the port — it carries a
# `raw` and a stamp, not serialization — so the payload's shape is where that
# lands: upstream's field set, its defaults, and what it omits.
private alias TextEmbeddingResponse = Crig::Embeddings::EmbeddingResponse
private alias ImageEmbeddingResponse = Crig::Embeddings::EmbeddingResponse
private alias EmbedOutputs = Crig::Effect::EmbedOutputs

private def text_reply : TextEmbeddingResponse
  TextEmbeddingResponse.new(
    [Crig::Embeddings::Embedding.new("one", [0.5, -0.25])],
    usage: Crig::Completion::Usage.new(input_tokens: 3, total_tokens: 3),
    provider: "voyageai",
    response_id: "reply-1",
  )
end

describe "an embedding reply's wire form" do
  # upstream serializes `model` even when absent (`#[serde(default)]` without
  # `skip_serializing_if`), omits the two request ids when absent, and omits a
  # null `raw`.
  it "writes the fields it has and the model even when absent" do
    value = JSON.parse(text_reply.to_json)

    value["provider"].as_s.should eq("voyageai")
    value["model"].raw.should be_nil
    value.as_h.has_key?("model").should be_true
    value["response_id"].as_s.should eq("reply-1")
    value.as_h.has_key?("provider_request_id").should be_false
    value.as_h.has_key?("raw").should be_false
    value["usage"]["input_tokens"].as_i64.should eq(3)
    value["embeddings"].as_a.size.should eq(1)
    value["embeddings"].as_a.first["document"].as_s.should eq("one")
    value["embeddings"].as_a.first["vec"].as_a.map(&.as_f).should eq([0.5, -0.25])
  end

  it "reads that shape back" do
    original = text_reply
    parsed = TextEmbeddingResponse.from_json(original.to_json)

    parsed.embeddings.size.should eq(1)
    parsed.embeddings.first.document.should eq("one")
    parsed.embeddings.first.vec.should eq([0.5, -0.25])
    parsed.usage.input_tokens.should eq(3)
    parsed.provider.should eq("voyageai")
    parsed.model.should be_nil
    parsed.response_id.should eq("reply-1")
  end

  it "keeps the provider's raw payload when one was attached" do
    reply = text_reply
    reply.raw = JSON.parse(%({"id":"reply-1"}))

    JSON.parse(reply.to_json)["raw"]["id"].as_s.should eq("reply-1")
  end

  # Upstream's `EmbedOutputs::Images` carries the same `EmbeddingResponse` the
  # text arm does, so an image reply has the one field set.
  it "gives the image reply the same field set" do
    reply = ImageEmbeddingResponse.new(
      [Crig::Embeddings::Embedding.new("sha256:abc", [0.25])],
      provider: "cohere",
    )

    value = JSON.parse(reply.to_json)
    value["provider"].as_s.should eq("cohere")
    value["embeddings"].as_a.first["document"].as_s.should eq("sha256:abc")

    parsed = ImageEmbeddingResponse.from_json(reply.to_json)
    parsed.embeddings.first.vec.should eq([0.25])
  end
end

describe "the embedding answer" do
  # upstream tags the enum `modality` and nests the reply under `response`.
  it "writes text embeddings under the texts modality" do
    outputs = EmbedOutputs.texts(text_reply)

    value = JSON.parse(outputs.to_json)
    value["modality"].as_s.should eq("texts")
    value["response"]["provider"].as_s.should eq("voyageai")
  end

  it "writes image embeddings under the images modality" do
    outputs = EmbedOutputs.images(
      ImageEmbeddingResponse.new([Crig::Embeddings::Embedding.new("sha256:abc", [0.25])]),
    )

    value = JSON.parse(outputs.to_json)
    value["modality"].as_s.should eq("images")
    value["response"]["embeddings"].as_a.first["vec"].as_a.first.as_f.should eq(0.25)
  end

  it "reads both modalities back" do
    texts = EmbedOutputs.from_json(EmbedOutputs.texts(text_reply).to_json)
    texts.kind.texts?.should be_true
    texts.texts.not_nil!.embeddings.size.should eq(1)

    images = EmbedOutputs.from_json(
      EmbedOutputs.images(ImageEmbeddingResponse.new([Crig::Embeddings::Embedding.new("d", [1.0])])).to_json,
    )
    images.kind.images?.should be_true
    images.images.not_nil!.embeddings.first.vec.should eq([1.0])
  end
end
