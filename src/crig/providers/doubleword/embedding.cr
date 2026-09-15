module Crig
  module Providers
    module Doubleword
      QWEN3_EMBEDDING_8B = "Qwen/Qwen3-Embedding-8B"

      struct EmbeddingModel
        include Crig::Embeddings::EmbeddingModel

        MAX_DOCUMENTS                     = 1024
        QWEN3_EMBEDDING_8B_MIN_DIMENSIONS =   32
        QWEN3_EMBEDDING_8B_DIMENSIONS     = 4096

        getter client : Client
        getter model : String
        getter ndims : Int32

        def initialize(
          @client : Client,
          @model : String,
          @ndims : Int32 = 0,
          @dimensions_requested : Bool = false,
        )
        end

        def self.make(client : Client, model : String, dims : Int32?) : self
          if dimensions = dims
            new(client, model, dimensions, true)
          else
            new(client, model, default_ndims(model))
          end
        end

        def self.with_ndims(client : Client, model : String, ndims : Int32) : self
          new(client, model, ndims, true)
        end

        def max_documents : Int32
          MAX_DOCUMENTS
        end

        def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
          documents = texts.to_a
          dimensions = wire_dimensions
          config = Crig::Providers::Internal::EmbeddingCompatible::Config.new(
            provider_name: "doubleword",
            requires_usage: false,
            supports_encoding_format: false,
            supports_user: false,
          )

          body = Crig::Providers::Internal::EmbeddingCompatible.build_request(
            @model,
            documents,
            dimensions,
            nil,
            nil,
            config,
          )

          response = @client.post_json("/embeddings", body)
          text = response.body
          Crig::Providers::Internal::EmbeddingCompatible.check_response_status(
            response.status_code,
            text,
            response.headers,
            config,
          )

          Crig::Providers::Internal::EmbeddingCompatible.parse_response(text, documents, config)
        end

        private def self.default_ndims(model : String) : Int32
          model == QWEN3_EMBEDDING_8B ? QWEN3_EMBEDDING_8B_DIMENSIONS : 0
        end

        private def wire_dimensions : Int32
          return 0 unless @dimensions_requested

          if @ndims <= 0
            raise Crig::Embeddings::EmbeddingError.invalid_parameter_value(
              "doubleword",
              "dimensions",
              "to be greater than zero",
            )
          end

          return @ndims unless @model == QWEN3_EMBEDDING_8B

          unless QWEN3_EMBEDDING_8B_MIN_DIMENSIONS <= @ndims <= QWEN3_EMBEDDING_8B_DIMENSIONS
            raise Crig::Embeddings::EmbeddingError.invalid_parameter_value(
              "doubleword",
              "dimensions",
              "to be between 32 and 4096",
            )
          end

          @ndims == QWEN3_EMBEDDING_8B_DIMENSIONS ? 0 : @ndims
        end
      end
    end
  end
end
