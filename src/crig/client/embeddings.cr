module Crig
  module Client
    # An embedding model with its wire and its transport erased (upstream
    # `DynModel<Embedding>`), for a caller that resolves a provider at runtime.
    # The pinned client surface hands out the wire-driven model, so this is the
    # only embedding capability a dyn client needs to name.
    alias ErasedEmbeddingModel = Crig::Driver::DynModel(
      Array(String),
      Crig::Embeddings::EmbeddingResponse,
      Crig::Driver::ErasedStream(Crig::Wire::Infallible, Crig::Embeddings::EmbeddingResponse),
    )

    # The dyn builder's embedding capability: a client that hands out an
    # embedding model. Every embedding-capable client answers it with its
    # pinned door erased.
    module EmbeddingsClientDyn
      abstract def erased_embedding(model : String, ndims : Int32? = nil) : ErasedEmbeddingModel
    end
  end
end
