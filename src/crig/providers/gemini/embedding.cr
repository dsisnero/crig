module Crig
  module Providers
    module Gemini
      EMBEDDING_001 = "gemini-embedding-001"
      EMBEDDING_004 = "text-embedding-004"

      struct EmbeddingValues
        include JSON::Serializable

        getter values : Array(Float64) = [] of Float64

        def initialize(@values : Array(Float64) = [] of Float64)
        end
      end

      struct EmbeddingResponse
        include JSON::Serializable

        getter embeddings : Array(EmbeddingValues)

        def initialize(@embeddings : Array(EmbeddingValues))
        end
      end

      # Gemini's batch embedding model (upstream `Embeddings` wire driven as a
      # model): the batches go through `Wire::Embeddings` — one request document per
      # text with `output_dimensionality` — and the fold pairs the reply's vectors
      # back onto the texts that were sent.
      #
      # This type is the client interface's door (`Crig::EmbeddingsClient` needs a
      # concrete `M`); the wire itself is reached directly as `Client#embedding`.
      # The hand-rolled `batchEmbedContents` body it used to carry was the port's
      # only duplicate implementation of an endpoint (retired 2026-11-20).
      struct EmbeddingModel
        include Crig::Embeddings::EmbeddingModel

        # The batch ceiling the wire reports.
        MAX_DOCUMENTS = Wire::EMBEDDING_MAX_DOCUMENTS

        getter client : Client
        getter model : String
        getter ndims : Int32

        def initialize(@client : Client, @model : String, @ndims : Int32)
        end

        # The width `model` publishes, from the wire's one table (upstream's
        # `model_default_ndims`).
        def self.model_default_ndims(model : String) : Int32?
          Wire::Embeddings.default_ndims(model)
        end

        # A model for `model`, taking the caller's width, else the model's published
        # one, else `768` — the wire resolves the same way.
        def self.make(client : Client, model : String, dims : Int32?) : self
          new(client, model, dims || model_default_ndims(model) || Wire::EMBEDDING_FALLBACK_NDIMS)
        end

        def self.with_model(client : Client, model : String, dims : Int32?) : self
          make(client, model, dims)
        end

        def max_documents : Int32
          MAX_DOCUMENTS
        end

        # The wire's model for this width, which is where the batch is built and
        # decoded.
        def driver
          @client.embedding(@model, @ndims)
        end

        def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
          driver.call(texts.to_a).embeddings
        end
      end

      struct Client
        include Crig::EmbeddingsClient(Crig::Providers::Gemini::EmbeddingModel)

        # The batch embedding model on Gemini's own wire (upstream
        # `client/gemini.rs`'s `embedding`): `embed_texts` folds the reply's
        # vectors onto the documents that were sent, and the width is the
        # caller's, else the model's published one, else `768`.
        #
        # The client-backed `EmbeddingModel` below predates the wire and still
        # serves `embedding_model`; retiring it in favour of this door is
        # registered in `plans/v43.md` Phase 9.
        def embedding(model : String, ndims : Int32? = nil)
          media_model(Wire::Embeddings.new(config, model, ndims))
        end

        def embedding_model(model : String) : Crig::Providers::Gemini::EmbeddingModel
          Crig::Providers::Gemini::EmbeddingModel.make(self, model, nil)
        end

        def embedding_model_with_ndims(model : String, ndims : Int32) : Crig::Providers::Gemini::EmbeddingModel
          Crig::Providers::Gemini::EmbeddingModel.make(self, model, ndims)
        end
      end
    end
  end
end
