require "../driver/dyn_model"
require "../effect/embed_inputs"
require "../effect/embed_modality"
require "../effect/embed_outputs"
require "../effect/handler_descriptor"
require "../effect/outcome"
require "../error_report"
require "./adapters"
require "./dispatch"
require "./reply"
require "./serve"

module Crig
  module Serve
    # A text embedding model as a handler (upstream's
    # `ModelAdapter<Embedding>`, #2538).
    #
    # It embeds texts and refuses images: a model's wire embeds one modality, so
    # the other half of `EmbedInputs` is a refusal rather than a request a wire
    # would answer with nonsense.
    class EmbeddingModelAdapter < Serve
      # The erased handle over an embedding model (`DynModel<Embedding>`).
      alias Model = Crig::Driver::DynModel(
        Array(String),
        Crig::Embeddings::EmbeddingResponse,
        Crig::Driver::ErasedStream(Crig::Wire::Infallible, Crig::Embeddings::EmbeddingResponse),
      )

      def initialize(@label : String, @model : Model)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        capabilities = @model.capabilities
        Crig::Effect::HandlerDescriptor.new(
          Crig::Effect.embed_key(@label),
          Crig::Effect::FamilyDescriptor.embed(
            @label,
            capabilities.max_documents,
            Crig::Effect::EmbedModality::Text,
            dims: capabilities.ndims,
          ),
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.embed?
          return Reply.failure(Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Embed, kind))
        end

        inputs = kind.inputs
        if inputs.nil?
          return Reply.failure(no_inputs)
        end

        documents = inputs.documents
        # Only the texts half of the inputs is this model's to embed.
        return Reply.failure(images_refused) unless documents

        response = @model.call(documents)
        Reply.outcome(
          Crig::Effect::Outcome.embeddings(Crig::Effect::EmbedOutputs.texts(response)),
        )
      rescue error : Crig::ProviderError
        Reply.failure(error.report)
      end

      private def images_refused : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::HandlerUnavailable,
          "a text embedding handler cannot embed images",
        )
      end

      private def no_inputs : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::HandlerUnavailable,
          "an embedding effect needs its inputs",
        )
      end
    end
  end
end
