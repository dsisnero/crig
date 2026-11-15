module Crig
  module Providers
    module OpenAI
      TEXT_EMBEDDING_3_LARGE = "text-embedding-3-large"
      TEXT_EMBEDDING_3_SMALL = "text-embedding-3-small"
      TEXT_EMBEDDING_ADA_002 = "text-embedding-ada-002"

      enum EncodingFormat
        Float
        Base64

        def to_wire : String
          to_s.downcase
        end

        # The encoding a stored name states (upstream's `snake_case` renaming).
        def self.from_wire?(name : String) : self?
          case name
          when "float"  then Float
          when "base64" then Base64
          end
        end
      end

      # One embedded input. A relay that omits `object` and `index` (Copilot's
      # multi-vendor route does) is still a vector; upstream defaults them to
      # the empty tag and position zero (upstream #2538).
      struct EmbeddingData
        include JSON::Serializable

        @[JSON::Field(default: "")]
        @object : String = ""
        getter object
        getter embedding : Array(Float64)
        @[JSON::Field(default: 0)]
        @index : Int32 = 0
        getter index

        def initialize(@embedding : Array(Float64), @object : String = "", @index : Int32 = 0)
        end
      end

      struct EmbeddingResponse
        include JSON::Serializable

        getter object : String
        getter data : Array(EmbeddingData)
        getter model : String
        getter usage : OpenAIUsage

        def initialize(@object : String, @data : Array(EmbeddingData), @model : String, @usage : OpenAIUsage)
        end
      end

      # Typed raw response from the compatible embedding wire. Missing `object`
      # and `model` fields default to empty strings; `usage` is optional, unlike
      # the strict `EmbeddingResponse` (upstream #2613). A relay may omit them
      # entirely, which is why the defaults are declared on the fields rather
      # than on their readers.
      struct CompatibleEmbeddingResponse
        include JSON::Serializable

        @[JSON::Field(default: "")]
        @object : String = ""
        getter object
        getter data : Array(EmbeddingData)
        @[JSON::Field(default: "")]
        @model : String = ""
        getter model
        @[JSON::Field(emit_null: false)]
        getter usage : OpenAIUsage?

        def initialize(@data : Array(EmbeddingData), @object : String = "", @model : String = "", @usage : OpenAIUsage? = nil)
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
          dims = ndims || ::Crig::Providers::OpenAI.model_dimensions_from_identifier(model) || 0
          new(client, model, dims)
        end

        def self.with_model(client : Client, model : String, ndims : Int32) : self
          new(client, model, ndims)
        end

        def self.with_encoding_format(client : Client, model : String, ndims : Int32, encoding_format : EncodingFormat) : self
          new(client, model, ndims, encoding_format)
        end

        def max_documents : Int32
          MAX_DOCUMENTS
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

        def embed_texts_with_usage(texts : Enumerable(String)) : Crig::Embeddings::EmbeddingResponse
          if @encoding_format == EncodingFormat::Base64
            raise Crig::Embeddings::EmbeddingError.unsupported_response_encoding("openai", "base64")
          end

          documents = texts.to_a

          body = OpenAI.build_json_any do |json|
            json.object do
              json.field "model", @model
              json.field "input" do
                json.array do
                  documents.each { |document| json.string(document) }
                end
              end
              if @ndims > 0 && @model != TEXT_EMBEDDING_ADA_002
                json.field "dimensions", @ndims
              end
              if encoding_format = @encoding_format
                json.field "encoding_format", encoding_format.to_wire
              end
              if user = @user
                json.field "user", user
              end
            end
          end

          response = @client.post_json("/embeddings", body.to_json)
          text = response.body

          if response.status_code >= 400
            raise Crig::Embeddings::EmbeddingError.from_http_response(response.status_code, text, response.headers)
          end

          parsed = JSON.parse(text)
          if parsed["error"]?
            raise Crig::Embeddings::EmbeddingError.from_http_response(response.status_code, text, response.headers)
          end

          Crig::Providers::Internal::EmbeddingCompatible.parse_response_with_usage(
            text,
            documents,
            Crig::Providers::Internal::EmbeddingCompatible::Config.new(provider_name: "openai"),
          )
        end
      end

      # The width OpenAI documents for a model identifier, or nil for one it
      # does not (upstream `embedding::model_dimensions_from_identifier`).
      def self.model_dimensions_from_identifier(identifier : String) : Int32?
        case identifier
        when TEXT_EMBEDDING_3_LARGE
          3072
        when TEXT_EMBEDDING_3_SMALL, TEXT_EMBEDDING_ADA_002
          1536
        end
      end

      struct Client
        include Crig::EmbeddingsClient(Crig::Providers::OpenAI::EmbeddingModel)
      end
    end
  end
end
