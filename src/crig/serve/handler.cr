require "./dispatch"
require "./observe"
require "./observed"
require "./reply"
require "./serve"

module Crig
  module Serve
    # The erased handler interface, implemented for every `Serve` (upstream's
    # object-safe `Handler`): the two calls a dispatcher makes without knowing the
    # handler's type. `handle` is where the reply observer runs.
    abstract class Handler
      # What the handler is, as the handler advertises it.
      abstract def descriptor : Crig::Effect::HandlerDescriptor

      # Serve one effect, and let the reply tell the dispatch's observer what it
      # answered.
      abstract def handle(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
    end

    # A handler as the erased interface sees it (upstream's blanket
    # `impl<T: Serve> Handler for T`): `descriptor` forwards, and `handle` serves
    # then observes, so recording cannot change what a consumer reads.
    #
    # The observer and the fold are read off the dispatch *after* serving: the
    # layers move the observer inward while they run, so what is still there is
    # the one this handler's reply answers (upstream reads the slot it captured
    # before serving; a Crystal dispatch is a reference, so there is one slot).
    class HandlerErased(H) < Handler
      def initialize(@handler : H)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        @handler.descriptor
      end

      def handle(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        streaming = dispatch.stream?
        folded = dispatch.folded
        reply = @handler.serve(kind, dispatch)
        reply.observed(streaming, dispatch.taken_observed, folded)
      end
    end
  end
end
