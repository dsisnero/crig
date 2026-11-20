require "../effect/effect_kind"
require "../effect/effect_id"
require "../observe/adapter_context"
require "./folded"
require "../tool/scopes"
require "./observe"
require "./observed"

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
    # attached, the observer that records what served it, the fold a layer's tap
    # reads, and the slot a layer's replacement verdict is named in.
    #
    # The provider context is *explicit* when a caller supplied it, and an
    # explicit one outranks one a run installed, whatever the order.
    #
    # A runtime's **scopes** ride here too: upstream holds `Arc<dyn Any>` values
    # and downcasts them, while Crystal cannot type an ivar or an array with
    # `Object`, so each handle travels in a `Tool::ScopeBox` and a reader narrows
    # it by type (`#with_scope`/`#scope`/`#scopes`).
    class Dispatch
      getter id : Crig::Effect::EffectId

      @streaming : Bool
      @adapter_context : Crig::Observe::AdapterContext?
      @adapter_context_explicit : Bool
      @replacement : Replacement
      @observed : Observed?
      @folded : Folded?
      @scopes : Crig::Tool::Scopes

      def initialize(@id : Crig::Effect::EffectId, @streaming : Bool)
        @adapter_context = nil
        @adapter_context_explicit = false
        @replacement = Replacement.new
        @observed = nil
        @folded = nil
        @scopes = Crig::Tool::Scopes.empty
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

      # Observe the original handler answer independently of layer verdicts. An
      # observer's own provider context is used unless a caller supplied one, and
      # replacing the observer replaces only what the observer derived.
      def with_observer(observer : Observe) : self
        @adapter_context = observer.adapter_context unless @adapter_context_explicit
        @observed = Observed.new(observer)
        self
      end

      # Attach one of a driver's runtime handles for this dispatch (upstream
      # `Dispatch::with_scope`): a nested call reads it back by type, and it lasts
      # no longer than the call it was attached for.
      def with_scope(handle : V) : self forall V
        @scopes.with(handle)
        self
      end

      # The handles this dispatch carries, in the order they were attached
      # (upstream `Dispatch::scopes`): what a tool call is lent for its length.
      def scopes : Crig::Tool::Scopes
        @scopes
      end

      # Attach a whole set of handles, after the ones already here (upstream
      # pushes each `Arc<dyn Any>` onto the dispatch's own vector): what an inline
      # dispatch does with the scopes its caller named.
      def with_scopes(scopes : Crig::Tool::Scopes) : self
        @scopes.merge(scopes)
        self
      end

      # The first handle of type `T`, or nil when none was attached (upstream
      # `Dispatch::scope`).
      def scope(type : T.class) : T? forall T
        @scopes.scope(T)
      end

      # The observer, taken out of this dispatch: a driver reads it after serving,
      # and a layer's inner dispatch owns it while that layer runs, so one
      # dispatch answers one observer.
      def taken_observed : Observed?
        observed = @observed
        @observed = nil
        observed
      end

      # The fold a layer's tap reads, when the layer chain attached one.
      def folded : Folded?
        @folded
      end

      # The dispatch was decided before any handler served it, by the layer
      # named: the record it opened is forgotten. The observer is told the
      # verdict, so an unanswered observer is not reported as a cancellation.
      def discard(layer : String) : Nil
        observed = taken_observed
        return unless observed

        observed.told!
        observed.observer.discard(layer)
      end

      # The layer named serves `kind` in place of the effect that began (same
      # family): the record's request is what the innermost handler served.
      def patched(kind : Crig::Effect::EffectKind) : Nil
        @observed.try(&.observer.patch(kind))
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
      # and scopes, the *same* replacement slot, and the observer moved inward —
      # so a verdict taken inside the layers is visible to the driver that built
      # this one, and one answer is told once.
      def for_inner(*, with_context : Bool = true, folded : Folded? = nil) : self
        inner = Dispatch.new(@id, @streaming)
        inner.share_from(self, with_context: with_context, folded: folded)
        inner
      end

      protected def share_from(outer : Dispatch, *, with_context : Bool, folded : Folded?) : Nil
        @replacement = outer.@replacement
        @observed = outer.taken_observed
        @folded = folded
        @scopes = outer.@scopes
        if with_context && (context = outer.@adapter_context)
          with_adapter_context(context)
        end
      end
    end
  end
end
