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
    end
  end
end
