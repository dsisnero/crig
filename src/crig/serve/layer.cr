require "../effect/effect_family"
require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "../error_kind"
require "../error_report"
require "./decision"
require "./dispatch"
require "./erased_handler"
require "./folded"
require "./intercept"
require "./layer_stream"
require "./reply"
require "./serve"
require "./verdict"

module Crig
  module Serve
    # A handler wrapped in a policy (upstream `serve::Layer`, #2538): a `Serve`
    # like any other, registered under the inner handler's descriptor with the
    # layer's name added, outermost first. Built with
    # `ErasedHandler#layered`.
    #
    # A unary dispatch is decided after its answer and answered as the verdict
    # says; a streaming one decides when the fold arrives, which is why only a
    # failure can replace it — the events before the fold were already delivered.
    class Layer < Serve
      def initialize(@inner : ErasedHandler, @intercept : Intercept)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        inner = @inner.descriptor
        Crig::Effect::HandlerDescriptor.new(
          inner.key,
          inner.family,
          [@intercept.name] + inner.layers,
        )
      end

      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        name = @intercept.name
        id = dispatch.id

        decision = @intercept.before(id, kind)
        case decision.kind
        in .proceed?
          serve_inner(kind, dispatch, id, name)
        in .patch?
          patched = decision.patched
          if patched.nil?
            dispatch.discard(name)
            return Reply.failure(internal(name, "a patch carries the effect to serve"))
          end
          if refusal = refusal(kind, patched, name)
            dispatch.discard(name)
            return Reply.failure(refusal)
          end

          dispatch.patched(patched)
          serve_inner(patched, dispatch, id, name)
        in .deny?
          report = decision.report || Crig::Serve.cancelled
          dispatch.discard(name)
          Reply.failure(report)
        end
      end

      # Why a patch may not be served, or nil when it may: a layer never changes
      # the effect's family or a tool call's bound name.
      private def refusal(
        kind : Crig::Effect::EffectKind,
        patched : Crig::Effect::EffectKind,
        name : String,
      ) : Crig::ErrorReport?
        if patched.family != kind.family
          return internal(
            name,
            "patched a #{kind.family.name} effect into a #{patched.family.name} effect; " \
            "a layer never changes the family",
          )
        end
        original = kind.tool_name
        replacement = patched.tool_name
        if original && replacement && original != replacement
          return internal(
            name,
            "patched tool target `#{original}` into `#{replacement}`; " \
            "a layer never changes the bound tool",
          )
        end

        nil
      end

      # The inner handler, with the fold this layer reads attached to its
      # dispatch, and the verdict applied to what it answered.
      private def serve_inner(
        kind : Crig::Effect::EffectKind,
        dispatch : Dispatch,
        id : Crig::Effect::EffectId,
        name : String,
      ) : Reply
        folded = Folded.new
        inner = dispatch.for_inner(folded: folded)
        reply = @inner.handle(kind, inner)

        unless dispatch.stream?
          answer = reply.into_outcome(folded)
          verdict = @intercept.after(id, kind, answer)
          # A replacement reaches the consumer; a keep is the handler's answer.
          if verdict.is_a?(Verdict::Replace)
            dispatch.replacement!(name)
            return Reply.answered(verdict.replacement)
          end
          return Reply.answered(answer)
        end

        layer = LayerStream.new(reply.into_stream, @intercept, id, kind, folded, dispatch)
        Reply.stream(Crig::Streaming::RelayStream.new(
          -> : Crig::Streaming::Relayed? do
            value = layer.next_item
            value.is_a?(Iterator::Stop) ? nil : value
          end,
        ))
      end

      # A failure this layer refuses a dispatch with, naming the layer.
      private def internal(name : String, message : String) : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::Internal,
          "layer `#{name}`: #{message}",
          retryable: false,
        )
      end
    end
  end
end
