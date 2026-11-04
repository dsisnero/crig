module Crig
  module Providers
    module OpenRouter
      enum EncodingFormat
        Float
        Base64

        def to_wire : String
          to_s.downcase
        end
      end

      struct EmbeddingData
        include JSON::Serializable

        getter object : String
        getter embedding : Array(Float64)
        getter index : Int32

        def initialize(@object : String, @embedding : Array(Float64), @index : Int32)
        end
      end

      struct EmbeddingResponse
        include JSON::Serializable

        getter object : String
        getter data : Array(EmbeddingData)
        getter model : String
        getter usage : Usage?
        getter id : String?

        def initialize(
          @object : String,
          @data : Array(EmbeddingData),
          @model : String,
          @usage : Usage? = nil,
          @id : String? = nil,
        )
        end
      end

      struct EmbeddingModel
        include Crig::Embeddings::EmbeddingModel

        MAX_DOCUMENTS = 1024

        getter client : Client
        getter model : String
        getter encoding_format : EncodingFormat?
        getter user : String?
        getter ndims : Int32

        def initialize(
          @client : Client,
          @model : String,
          @ndims : Int32,
          @encoding_format : EncodingFormat? = nil,
          @user : String? = nil,
        )
        end

        def self.make(client : Client, model : String, ndims : Int32?) : self
          new(client, model, ndims || 0)
        end

        def self.with_model(client : Client, model : String, ndims : Int32) : self
          new(client, model, ndims)
        end

        def self.with_encoding_format(client : Client, model : String, ndims : Int32, encoding_format : EncodingFormat) : self
          new(client, model, ndims, encoding_format)
        end

        # The dialect's batch limit (upstream `EmbeddingQuirks::max_documents`).
        def max_documents : Int32
          wire.provider.dialect.quirks.embedding.max_documents
        end

        def encoding_format(encoding_format : EncodingFormat) : self
          self.class.new(@client, @model, @ndims, encoding_format, @user)
        end

        def user(user : String) : self
          self.class.new(@client, @model, @ndims, @encoding_format, user)
        end

        def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
          embed_texts_with_usage(texts).embeddings
        end

        # Embed through the v0.43 embeddings wire (upstream
        # `providers/openai/wire/modality.rs` over the OPENROUTER dialect): the
        # wire encodes the request the dialect accepts, the operation's fold
        # pairs the reply's vectors with the documents sent, and the driver
        # writes its facts onto the response. The client's app identity travels
        # as request headers.
        def embed_texts_with_usage(texts : Enumerable(String)) : Crig::Embeddings::EmbeddingResponse
          documents = texts.to_a
          wire_model.call(documents)
        rescue error : Crig::ProviderError
          # Upstream reports these as request errors; the embedding client keeps
          # its own error family until Phase 4 unifies them. The driver has
          # already unwrapped the wire's encode failure, so only a request
          # failure is translated here.
          raise error unless error.kind.request?
          raise Crig::Embeddings::EmbeddingError.new(error.message || "openrouter refused the embedding request")
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Embeddings,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        private def wire : Crig::Providers::OpenAI::Wire::Embeddings
          wire = @client.config.embedding(@model, @ndims.zero? ? nil : @ndims)
          if format = wire_encoding_format
            wire = wire.with_encoding_format(format)
          end
          if user = @user
            wire = wire.with_user(user)
          end
          wire.with_headers(@client.identity_headers)
        end

        # The wire's own encoding-format enum, which is the same two spellings.
        private def wire_encoding_format : Crig::Providers::OpenAI::EncodingFormat?
          format = @encoding_format || return

          case format
          in .float?  then Crig::Providers::OpenAI::EncodingFormat::Float
          in .base64? then Crig::Providers::OpenAI::EncodingFormat::Base64
          end
        end
      end

      struct Client
        include Crig::EmbeddingsClient(Crig::Providers::OpenRouter::EmbeddingModel)
      end
    end
  end
end
