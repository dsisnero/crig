require "../effect/effect_family"
require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "../effect/outcome"
require "../effect/retrieve_query"
require "../effect/retrieved_documents"
require "../error_report"
require "../vector_store"
require "./dispatch"
require "./reply"
require "./serve"

module Crig
  module Serve
    # A vector-store index as a handler (upstream `serve::adapters::
    # RetrieveAdapter`, #2538).
    #
    # The bare `retrieve` key is an agent's own index; `labelled` serves one under
    # `retrieve:<label>`, so a host can run several on one bus. The index's filter
    # type is the caller's — a search crosses the bus as the dynamic request, and a
    # store that needs a typed filter rebuilds it on its own side, which is why the
    # adapter asks only for the two search calls.
    class RetrieveAdapter(I) < Serve
      # The wrapped index.
      getter index : I
      # The label it is served under, or nil for an agent's own index.
      getter label : String?

      def initialize(@index : I, @label : String? = nil)
      end

      # Wrap `index` under `retrieve:<label>`.
      def self.labelled(label : String, index : I) : RetrieveAdapter(I) forall I
        new(index, label)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        named = @label
        Crig::Effect::HandlerDescriptor.new(
          named ? Crig::Effect.retrieve_key(named) : Crig::Effect::HandlerKey.from("retrieve"),
          Crig::Effect::FamilyDescriptor.retrieve,
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.retrieve?
          return Reply.failure(Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Retrieve, kind))
        end

        query = kind.query
        return Reply.failure(unserved) unless query

        request = query.request
        answer =
          case query.kind
          in .top_n?
            Crig::Effect::RetrievedDocuments.scored(
              @index.top_n_results(request).map { |result| {result.score, result.id, result.document} },
            )
          in .top_n_ids?
            Crig::Effect::RetrievedDocuments.ids(
              @index.top_n_ids(request).map { |result| {result.score, result.id} },
            )
          end
        Reply.outcome(Crig::Effect::Outcome.documents(answer))
      rescue error : Crig::ProviderError
        Reply.failure(error.report)
      end

      private def unserved : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::HandlerUnavailable,
          "a retrieve effect needs its query",
        )
      end
    end
  end
end
