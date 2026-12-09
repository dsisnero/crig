module Crig
  module VectorStore
    # One document a vector store returns (upstream `VectorSearchResult`): the
    # backend's score, the document's id, and the stored document read back as
    # `T`, most similar first in the order the index answers.
    struct VectorSearchResult(T)
      include JSON::Serializable

      # The backend's similarity score; its scale and direction follow the
      # backend's metric.
      getter score : Float64
      # The backend's document id.
      getter id : String
      # The stored document, deserialized as `T`.
      getter document : T

      def initialize(@score : Float64, @id : String, @document : T)
      end

      def ==(other : self) : Bool
        @score == other.score && @id == other.id && @document == other.document
      end
    end

    # One document id a vector store returns (upstream `VectorSearchIdResult`):
    # the same score and id without the document, for a caller that only ranks.
    struct VectorSearchIdResult
      include JSON::Serializable

      # The backend's similarity score; its scale and direction follow the
      # backend's metric.
      getter score : Float64
      # The backend's document id.
      getter id : String

      def initialize(@score : Float64, @id : String)
      end

      def ==(other : self) : Bool
        @score == other.score && @id == other.id
      end
    end
  end
end
