require "../wire/operation"
require "../wire/call"
require "../embeddings/image_embedding_response"
require "../embeddings/image_document"
require "../telemetry/span_builder"
require "./embedded"
require "./traced"

module Crig
  module Operation
    # Embedding a batch of images (upstream `operation::ImageEmbedding`, #2538):
    # the request is the images' encoded bytes, and the reply is their vectors.
    #
    # The fold names each input by its digest (`Embeddings.image_document`), so
    # an image has no text and its bytes never travel back in a response.
    class ImageEmbedding < Crig::Wire::Operation
      alias Request = Array(Bytes)
      alias Event = Crig::Wire::Infallible
      alias End = Crig::Embeddings::ImageEmbeddingResponse
      alias Response = Crig::Embeddings::ImageEmbeddingResponse
      alias Fold = Crig::Operation::Traced(ImageEmbedding, Embedded)

      # The fold that will zip the reply's vectors onto `request`'s digests,
      # recording the response on the call's canonical embedding span.
      def fold(request : Request, call : Crig::Wire::Call) : Fold
        documents = request.map { |bytes| Crig::Embeddings.image_document(bytes) }
        telemetry = call.wire.telemetry.try(&.call(call.mode)) ||
                    Crig::Telemetry::GenAiOperation::Embeddings
        span = Crig::Telemetry::SpanBuilder.new(
          call.wire.name,
          call.wire.model || "",
          telemetry,
        ).build
        call.instrument(span)
        Fold.new(Embedded.new(documents, call.wire.name, call.wire.capabilities), span)
      end
    end
  end
end
