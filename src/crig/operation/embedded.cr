require "../wire/fold"
require "../wire/capabilities"
require "../wire/reply"
require "../embeddings/embedding"
require "./stamp"

module Crig
  module Operation
    # The fold of an embedding reply (upstream `operation::Embedded`, #2538):
    # the reply's vectors paired positionally with the documents that were
    # sent. Finishing rejects unequal vector and document counts, and widths
    # that contradict the width the caller declared, then writes the driver's
    # facts onto the response.
    class Embedded
      include Crig::Wire::Fold

      # The documents the request sent, and the provider and capabilities the
      # reply is checked against.
      getter documents : Array(String)
      getter provider : String
      getter capabilities : Crig::Wire::Capabilities

      def initialize(
        @documents : Array(String),
        @provider : String,
        @capabilities : Crig::Wire::Capabilities,
      )
      end

      # A fold that will zip its vectors onto `documents`, for the call it
      # describes (upstream `Embedded::over`): the provider and the capabilities
      # are the wire's own, so a reply is checked against the width the endpoint
      # published rather than one a caller restates.
      def self.over(documents : Array(String), call : Crig::Wire::Call) : self
        new(documents, call.wire.name, call.wire.capabilities)
      end

      # An embedding reply carries no events.
      def absorb(_event : Crig::Wire::Infallible) : Nil
      end

      # The reply's vectors, paired with the inputs they belong to.
      def finish(
        end_value : Crig::Embeddings::EmbeddingResponse | Crig::Embeddings::ImageEmbeddingResponse,
        reply : Crig::Wire::Reply,
      ) : Crig::Embeddings::EmbeddingResponse | Crig::Embeddings::ImageEmbeddingResponse
        vectors = end_value.embeddings
        @capabilities.honour_declaration(@provider, vectors.map(&.vec.size))
        if vectors.size != @documents.size
          raise Crig::ProviderError.response(
            "provider returned #{vectors.size} embeddings for #{@documents.size} documents"
          )
        end
        embeddings = @documents.zip(vectors).map do |document, vector|
          Crig::Embeddings::Embedding.new(document, vector.vec)
        end
        end_value.embeddings = embeddings
        end_value.stamp(reply)
        end_value
      end
    end
  end
end
