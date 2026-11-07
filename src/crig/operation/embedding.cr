require "../wire/operation"
require "../wire/call"
require "../embeddings/embedding"
require "../telemetry/span_builder"
require "./embedded"
require "./traced"

module Crig
  module Operation
    # Embedding a batch of texts (upstream `operation::Embedding`, #2538):
    # the request is the documents, the reply is their vectors, and the fold
    # pairs the two positionally and records the response on the call's span.
    class Embedding < Crig::Wire::Operation
      alias Request = Array(String)
      alias Event = Crig::Wire::Infallible
      alias End = Crig::Embeddings::EmbeddingResponse
      alias Response = Crig::Embeddings::EmbeddingResponse
      alias Fold = Crig::Operation::Traced(Embedding, Embedded)

      # The fold that will zip the reply's vectors onto `request`, recording
      # the response on the call's canonical embedding span.
      def fold(request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) ||
                    Crig::Telemetry::GenAiOperation::Embeddings
        span = Crig::Telemetry::SpanBuilder.new(
          call.wire.name,
          call.wire.model || "",
          telemetry,
        ).build
        call.instrument(span)
        Fold.new(Embedded.new(request, call.wire.name, call.wire.capabilities), span)
      end
    end
  end
end
