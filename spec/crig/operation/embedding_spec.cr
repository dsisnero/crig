require "../../spec_helper"
require "../../support/wire_embedding"

# Characterization of `operation/modality.rs`'s embedding fold (upstream
# #2538): the reply's vectors are paired with the documents sent, and the
# driver's facts are written onto the response.
describe "Operation::Embedding (v0.43)" do
  it "writes the driver's facts over what a decoder wrote" do
    response = WireSpecEmbedding.fold_for(["doc"]).finish(WireSpecEmbedding.decoded, WireSpecEmbedding.reply)

    response.provider.should eq("wire")
    response.provider_request_id.should eq("req-1")
    response.raw.should eq(WireSpecEmbedding.reply.raw)
    response.model.should be_nil
    response.embeddings[0].document.should eq("doc")
  end

  it "leaves a fact the transport did not report unset" do
    silent = WireSpecEmbedding.reply(raw: JSON::Any.new(nil), provider_request_id: nil)

    response = WireSpecEmbedding.fold_for(["doc"]).finish(WireSpecEmbedding.decoded, silent)

    response.provider_request_id.should be_nil
    response.raw.raw.should be_nil
  end

  it "treats an empty request id the reply carries as no id" do
    response = WireSpecEmbedding.fold_for(["doc"])
      .finish(WireSpecEmbedding.decoded, WireSpecEmbedding.reply(provider_request_id: ""))

    response.provider_request_id.should be_nil
  end

  it "drops a response id the provider reported empty" do
    response = WireSpecEmbedding.fold_for(["doc"])
      .finish(WireSpecEmbedding.decoded(response_id: ""), WireSpecEmbedding.reply)

    response.response_id.should be_nil
  end

  it "pairs the reply's vectors with the documents in request order" do
    decoded = Crig::Embeddings::EmbeddingResponse.new([
      Crig::Embeddings::Embedding.new("", [1.0, 2.0]),
      Crig::Embeddings::Embedding.new("", [3.0, 4.0]),
    ])

    response = WireSpecEmbedding.fold_for(["first", "second"])
      .finish(decoded, WireSpecEmbedding.reply)

    response.embeddings.map(&.document).should eq(["first", "second"])
    response.embeddings.map(&.vec).should eq([[1.0, 2.0], [3.0, 4.0]])
  end

  it "rejects a reply whose vector count differs from the documents sent" do
    error = expect_raises(Crig::ProviderError, /provider returned 1 embeddings for 2 documents/) do
      WireSpecEmbedding.fold_for(["first", "second"]).finish(WireSpecEmbedding.decoded, WireSpecEmbedding.reply)
    end
    error.kind.should eq(Crig::ErrorKind::Response)
  end

  it "rejects a width that contradicts the one the caller declared" do
    capabilities = Crig::Wire::Capabilities.embedding(32, 768).declaring(768)

    expect_raises(Crig::ProviderError, /2-dimension vectors/) do
      WireSpecEmbedding.fold_for(["doc"], capabilities)
        .finish(WireSpecEmbedding.decoded(vectors: [0.5, 0.25]), WireSpecEmbedding.reply)
    end
  end

  it "accepts a width matching the one the caller declared" do
    capabilities = Crig::Wire::Capabilities.embedding(32, 2).declaring(2)

    response = WireSpecEmbedding.fold_for(["doc"], capabilities)
      .finish(WireSpecEmbedding.decoded(vectors: [0.5, 0.25]), WireSpecEmbedding.reply)

    response.embeddings[0].vec.should eq([0.5, 0.25])
  end
end
