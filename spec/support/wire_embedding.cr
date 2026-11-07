require "../spec_helper"

# Helpers for the embedding operation's fold cells (upstream
# `operation/modality/tests.rs`): a fold over the documents a request sent, a
# reply as the driver saw it, and a reply as a decoder wrote it.
module WireSpecEmbedding
  def self.fold_for(
    documents : Array(String),
    capabilities : Crig::Wire::Capabilities = Crig::Wire::Capabilities.new,
  ) : Crig::Operation::Embedding::Fold
    op = Crig::Operation::Embedding.new
    descriptor = Crig::Wire::Descriptor.new("wire").capabilities(capabilities)
    op.fold(documents, Crig::Wire::Call.new(descriptor, Crig::Wire::Mode::Unary))
  end

  def self.reply(
    provider : String = "wire",
    raw : JSON::Any = JSON.parse(%({"id":"body","unmodeled":true})),
    provider_request_id : String? = "req-1",
  ) : Crig::Wire::Reply
    Crig::Wire::Reply.new(provider: provider, raw: raw, provider_request_id: provider_request_id)
  end

  # A reply as a decoder wrote it: its own provider, ids, and a blank model.
  def self.decoded(
    vectors : Array(Float64) = [0.5],
    model : String? = "",
    response_id : String? = nil,
    provider : String = "decoder",
  ) : Crig::Embeddings::EmbeddingResponse
    Crig::Embeddings::EmbeddingResponse.new(
      [Crig::Embeddings::Embedding.new("", vectors)],
      provider: provider,
      model: model,
      response_id: response_id,
      provider_request_id: "decoder-req",
    )
  end
end
