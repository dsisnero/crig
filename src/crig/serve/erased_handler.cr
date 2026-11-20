require "./handler"
require "./intercept"
require "./layer"
require "./serve"

module Crig
  module Serve
    # A shared, type-erased handler (upstream `serve::ErasedHandler`). It is
    # itself a `Serve`, so an erased handler can be registered, re-erased or
    # layered; erasing again adds another box, which is why `ptr_eq` reports the
    # allocations rather than the handlers.
    class ErasedHandler < Serve
      getter handler : Handler

      def initialize(handler : Serve)
        @handler = HandlerErased.new(handler)
      end

      def descriptor : Crig::Effect::HandlerDescriptor
        @handler.descriptor
      end

      # Forwards serving to the boxed handler; upstream's `impl Serve for
      # ErasedHandler` adds only a second boxed future.
      def serve(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        handle(kind, dispatch)
      end

      # Serve one effect: the driver's call, straight to the boxed handler.
      def handle(kind : Crig::Effect::EffectKind, dispatch : Dispatch) : Reply
        @handler.handle(kind, dispatch)
      end

      # Whether two erased handlers are the same allocation.
      def ptr_eq(other : self) : Bool
        @handler.same?(other.handler)
      end

      # This handler wrapped in `intercept` (upstream `ErasedHandler::layered`):
      # the layer sees every dispatch before this handler does and every answer
      # after. `handler.layered(a).layered(b)` runs `b.before` first and `a.after`
      # first.
      def layered(intercept : Intercept) : self
        self.class.new(
          Crig::Serve::Layer.new(self, intercept).as(Crig::Serve::Serve),
        )
      end
    end
  end
end
