require "../completion/model_ref"
require "../driver/dyn_model"
require "../effect/handler_descriptor"
require "../effect/outcome"
require "../error_report"
require "./adapters"
require "./dispatch"
require "./reply"
require "./serve"

module Crig
  module Serve
    # A completion model as a handler (upstream's
    # `ModelAdapter<Completion>`, #2538). Upstream has one generic adapter with an
    # impl per operation; Crystal states the three as three classes, because a
    # generic type resolves no associated `Op::Response` or `Op::Event` in a
    # signature.
    #
    # The descriptor carries the model's label and its capability snapshot, a
    # unary effect runs the model's `call`, and a streaming one relays the model's
    # stream. The dispatch's provider context is what an attempt is observed
    # under, so it reaches the driver instead of being dropped here.
    class CompletionModelAdapter < Serve
      # The erased handle over a completion model (`DynModel<Completion>`).
      alias Model = Crig::Driver::DynModel(
        Crig::Completion::Request::CompletionRequest,
        Crig::Completion::CompletionResponse(JSON::Any),
        Crig::Driver::ErasedStream(
          Crig::Streaming::StreamEvent,
          Crig::Completion::CompletionResponse(JSON::Any),
        ),
      )

      def initialize(@label : Crig::Completion::ModelRef, @model : Model)
      end

      # Wrap `model` under `label`.
      def self.new(label : String, model : Model) : self
        new(Crig::Completion::ModelRef.from(label), model)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        Crig::Effect::HandlerDescriptor.new(
          Crig::Effect.model_key(@label.as_str),
          Crig::Effect::FamilyDescriptor.completion(@label, @model.capabilities.completion),
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        unless kind.kind.completion?
          return Reply.failure(
            Crig::Serve.wrong_family(Crig::Effect::EffectFamily::Completion, kind),
          )
        end

        request = kind.request
        if request.nil?
          return Reply.failure(unserved(kind))
        end

        kind.stream? ? stream_reply(request, dispatch) : call_reply(request, dispatch)
      end

      # A unary answer, folded by the driver and erased onto the bus.
      private def call_reply(
        request : Crig::Completion::Request::CompletionRequest,
        dispatch : Dispatch,
      ) : Reply
        response =
          if context = dispatch.adapter_context
            @model.call_observed(request, context)
          else
            @model.call(request)
          end
        Reply.outcome(Crig::Effect::Outcome.completion(response))
      rescue error : Crig::ProviderError
        Reply.failure(error.report)
      end

      # The model's own stream, relayed: its items as the bus carries them, then
      # the response it folds into. A request the model cannot encode fails here;
      # every later failure arrives in-band, as the relay's raising pull.
      private def stream_reply(
        request : Crig::Completion::Request::CompletionRequest,
        dispatch : Dispatch,
      ) : Reply
        relay =
          if context = dispatch.adapter_context
            @model.relay_observed(request, context)
          else
            @model.relay(request)
          end
        Reply.stream(relay)
      rescue error : Crig::ProviderError
        Reply.failure(error.report)
      end

      private def unserved(kind : Crig::Effect::EffectKind) : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::HandlerUnavailable,
          "a streaming completion handler needs its request (got `#{kind.name}`)",
        )
      end
    end
  end
end
