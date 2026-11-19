require "../effect/effect_id"
require "../observe/adapter_context"

module Crig
  module Serve
    # The shared slot a layer's replacement verdict is named in (upstream's
    # `Arc<Mutex<Option<String>>>`): a reference, so every inner dispatch and the
    # driver's own handle see one value.
    class Replacement
      property name : String?
    end

    # The context for one effect dispatch (upstream `serve::Dispatch`, #2538).
    #
    # It carries what a handler needs about the exchange rather than the payload:
    # the effect's id, whether the consumer asked for a stream, the provider
    # observation context this invocation runs under, the scopes a runtime
    # attached, and the slot a layer's replacement verdict is named in.
    #
    # The provider context is *explicit* when a caller supplied it, and an
    # explicit one outranks one a run installed, whatever the order.
    #
    # A runtime's **scopes** are not here yet: they need a typed slot (upstream
    # holds `Arc<dyn Any>` and downcasts; Crystal can type neither an ivar nor an
    # array with `Object`). Registered in `plans/v43.md` Phase 12 with the port's
    # `ToolContext` typed map as the shape to copy.
    class Dispatch
      getter id : Crig::Effect::EffectId

      @streaming : Bool
      @adapter_context : Crig::Observe::AdapterContext?
      @adapter_context_explicit : Bool
      @replacement : Replacement

      def initialize(@id : Crig::Effect::EffectId, @streaming : Bool)
        @adapter_context = nil
        @adapter_context_explicit = false
        @replacement = Replacement.new
      end

      # Whether the consumer requested streaming delivery.
      def stream? : Bool
        @streaming
      end

      # The provider observation context this invocation runs under, if any.
      def adapter_context : Crig::Observe::AdapterContext?
        @adapter_context
      end

      # Whether the context came from the caller rather than from the run.
      def explicit_adapter_context? : Bool
        @adapter_context_explicit
      end

      # Supply the provider context for this invocation, independently of the
      # request data. An explicit context takes precedence over one a run
      # installed, and survives forwarding through layers.
      def with_adapter_context(context : Crig::Observe::AdapterContext) : self
        @adapter_context = context
        @adapter_context_explicit = true
        self
      end

      # The name of the layer whose answer the consumer receives, once one
      # replaced the handler's. Nil until then.
      def replaced_by : String?
        @replacement.name
      end

      # Name the layer that replaced the answer. The outermost layer to say so is
      # the one the consumer's answer is from, so a later name wins.
      def replacement!(layer : String) : Nil
        @replacement.name = layer
      end

      # The dispatch a handler's inner call runs under: the same effect, context
      # and scopes, and the *same* replacement slot, so a verdict taken inside
      # the layers is visible to the driver that built this one.
      def for_inner(*, with_context : Bool = true) : self
        inner = Dispatch.new(@id, @streaming)
        inner.share_from(self, with_context: with_context)
        inner
      end

      protected def share_from(outer : Dispatch, *, with_context : Bool) : Nil
        @replacement = outer.@replacement
        if with_context && (context = outer.@adapter_context)
          with_adapter_context(context)
        end
      end
    end
  end
end
