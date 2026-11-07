require "../wire/operation"
require "../wire/call"
require "../rerank"
require "../telemetry/span_builder"
require "./stamped"
require "./traced"

module Crig
  module Operation
    # Ordering documents by relevance to a query (upstream
    # `operation::RerankRequest` and `operation::Rerank`, #2538): the request
    # names the query and the documents, the provider answers with a ranking,
    # and the fold stamps the driver's facts on it.
    #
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
      alias Fold = Crig::Operation::Traced(Rerank, Stamped(Rerank))

      # The stamping fold, recording the response on the call's canonical
      # rerank span.
      def fold(_request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) ||
                    Crig::Telemetry::GenAiOperation::Rerank
        span = Crig::Telemetry::SpanBuilder.new(
          call.wire.name,
          call.wire.model || "",
          telemetry,
        ).build
        call.instrument(span)
        Fold.new(Stamped(Rerank).new, span)
      end
    end
  end
end
