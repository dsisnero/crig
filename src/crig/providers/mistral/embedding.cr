module Crig
  module Providers
    module Mistral
      MISTRAL_EMBED   = "mistral-embed"
      CODESTRAL_EMBED = "codestral-embed"
      MAX_DOCUMENTS   = 256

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

        getter id : String
        getter object : String
        getter model : String
        getter usage : Usage
        getter data : Array(EmbeddingData)

        def initialize(@id : String, @object : String, @model : String, @usage : Usage, @data : Array(EmbeddingData))
        end
      end
    end
  end
end
