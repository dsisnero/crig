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
    end
  end
end
