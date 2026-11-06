require "../wire/operation"
require "../wire/call"
require "../embeddings/image_embedding_response"
require "../embeddings/image_document"
require "./embedded"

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
      alias Fold = Embedded

      # The fold that will zip the reply's vectors onto `request`'s digests.
      def fold(request : Request, call : Crig::Wire::Call) : Fold
        documents = request.map { |bytes| Crig::Embeddings.image_document(bytes) }
        Fold.new(documents, call.wire.name, call.wire.capabilities)
      end
    end
  end
end
