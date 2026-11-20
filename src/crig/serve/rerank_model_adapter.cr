require "../driver/dyn_model"
require "../effect/handler_descriptor"
require "../effect/outcome"
require "../error_report"
require "../operation/rerank"
require "./adapters"
require "./dispatch"
require "./reply"
require "./serve"

module Crig
  module Serve
    # A reranking model as a handler (upstream's `ModelAdapter<Rerank>`, #2538):
    # the effect's query and documents become the operation's request, and the
    # ranking is the answer.
    class RerankModelAdapter < Serve
      # The erased handle over a reranking model (`DynModel<Rerank>`).
      alias Model = Crig::Driver::DynModel(
        Crig::Operation::RerankRequest,
        Crig::RerankResponse,
        Crig::Driver::ErasedStream(Crig::Wire::Infallible, Crig::RerankResponse),
      )

      def initialize(@label : String, @model : Model)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        Crig::Effect::HandlerDescriptor.new(
          Crig::Effect.rerank_key(@label),
          Crig::Effect::FamilyDescriptor.rerank(@label, @model.capabilities.max_documents),
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.rerank?
          return Reply.failure(Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Rerank, kind))
        end

        published = kind.rerank_request
        if published.nil?
          return Reply.failure(no_request)
        end

        response = @model.call(
          Crig::Operation::RerankRequest.new(published.query, published.documents),
        )
        Reply.outcome(Crig::Effect::Outcome.reranked(response))
      rescue error : Crig::ProviderError
        Reply.failure(error.report)
      end

      private def no_request : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::HandlerUnavailable,
          "a rerank effect needs its request",
        )
      end
    end
  end
end
