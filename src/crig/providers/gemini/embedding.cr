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
    end
  end
end
