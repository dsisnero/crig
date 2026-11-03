require "../wire/operation"
require "../wire/call"
require "../rerank"
require "./stamped"

module Crig
  module Operation
    # Ordering documents by relevance to a query (upstream
    # `operation::RerankRequest` and `operation::Rerank`, #2538): the request
    # names the query and the documents, the provider answers with a ranking,
    # and the fold stamps the driver's facts on it.
    #
    # The call's span (upstream's `Traced` fold) is owed by Phase 6 —
    # registered in `plans/v43.md` Phase 6's "Deferred into this phase" list, as
    # the completion operation's is.
    struct RerankRequest
      # What the documents are ordered against.
      getter query : String
      # The documents to order, in input order.
      getter documents : Array(String)

      def initialize(@query : String, @documents : Array(String))
      end
    end

    class Rerank < Crig::Wire::Operation
      alias Request = RerankRequest
      alias Event = Crig::Wire::Infallible
      alias End = Crig::RerankResponse
      alias Response = Crig::RerankResponse
      alias Fold = Stamped(Rerank)

      def fold(_request : Request, _call : Crig::Wire::Call) : Fold
        Fold.new
      end
    end
  end
end
