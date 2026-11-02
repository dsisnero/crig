require "../wire/operation"
require "../wire/call"
require "../embeddings/embedding"
require "./embedded"

module Crig
  module Operation
    # Embedding a batch of texts (upstream `operation::Embedding`, #2538):
    # the request is the documents, the reply is their vectors, and the fold
    # pairs the two positionally.
    #
    # The call's span (upstream's `Traced` fold) awaits the Phase 6 telemetry
    # slice, as the completion operation's does.
    class Embedding < Crig::Wire::Operation
      alias Request = Array(String)
      alias Event = Crig::Wire::Infallible
      alias End = Crig::Embeddings::EmbeddingResponse
      alias Response = Crig::Embeddings::EmbeddingResponse
      alias Fold = Embedded

      # The fold that will zip the reply's vectors onto `request`.
      def fold(request : Request, call : Crig::Wire::Call) : Fold
        Fold.new(request, call.wire.name, call.wire.capabilities)
      end
    end
  end
end
