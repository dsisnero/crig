require "../completion/native/origin"
require "../effect/delivery"
require "../effect/effect_id"
require "../effect/effect_kind"
require "../effect/handler_descriptor"
require "../effect/handler_key"
require "../effect/outcome"
require "../error_report"
require "../observe/adapter_context"
require "../streaming/event"
require "../tool/result_context"

module Crig
  module Serve
    # The recorded parent dispatch and stable program scope of one dispatch
    # (upstream `serve::Origin`, #2538), without live runtime handles.
    struct Origin
      # The dispatch this one was made from, when a handler made it.
      getter parent : Crig::Effect::EffectId?
      # The scope of the program that made it, when its dispatcher was scoped.
      getter scope : String?

      def initialize(@parent : Crig::Effect::EffectId? = nil, @scope : String? = nil)
      end

      # An origin that records neither, as upstream's `Default` gives.
      def self.default : self
        new
      end
    end

    # What a driver tells about the dispatches it serves (upstream
    # `serve::Recorder`, #2538).
    #
    # A driver calls `#handlers` when recording starts (and as each handler is
    # installed), `#begin` as each dispatch is handed to its handler, `#event`
    # for every streamed item when `#keep_events?` says so, `#tool_output` when a
    # tool published something, and `#resolve` when the answer is known.
    #
    # **No implementation ships** (`plans/v43.md`, dated **Packaging decisions**).
    # Upstream's only two live in `rig-agent`'s bus and `rig-cassette`'s effect log,
    # neither of which is this port's parity target; what a host gets here is the
    # interface, and the journal under `spec/support/` proves it writes the port's
    # wire form (`EffectRecord`). A host that wants a log implements this.
    #
    # The optional half is defaulted, as upstream defaults it: a recorder with no
    # provider-observation context, no delivery tracking and no interest in an
    # error item after a terminal is a complete recorder.
    abstract class Recorder
      # Optional provider-observation context for a dispatch after `#begin`. This is
      # runtime-only: observations do not belong in the effect log. Return the same
      # logical context when asked again for the same dispatch; an explicit
      # invocation context on the dispatch takes precedence.
      def adapter_context(id : Crig::Effect::EffectId) : Crig::Observe::AdapterContext?
        nil
      end

      # Declare that this runtime records consumer-visible delivery boundaries. A
      # handler-only recorder may ignore this optional scheduling metadata.
      def begin_delivery_tracking : Nil
      end

      # A transition at the consumer boundary, after collection rather than when a
      # handler produces a value. Order within a batch is call order.
      def delivery(delivery : Crig::Effect::Delivery) : Nil
      end

      # This recording includes visibility outside the runtime's supported
      # observation boundary and cannot prove policy-visible replay.
      def unsupported_delivery(reason : String) : Nil
      end

      # The handlers the driver serves: those registered when recording started,
      # then each one installed later, as it is installed. A key described again is
      # the same handler re-registered; the latest description stands.
      abstract def handlers(handlers : Array(Crig::Effect::HandlerDescriptor)) : Nil

      # A dispatch begins: its id, the key it was routed to, the effect, and where
      # it came from (its parent and scope).
      abstract def begin(
        id : Crig::Effect::EffectId,
        key : Crig::Effect::HandlerKey,
        kind : Crig::Effect::EffectKind,
        origin : Origin,
      ) : Nil

      # Removes a begun dispatch a layer decided before handler execution. A replay
      # reruns layer decisions rather than recording them as handler outcomes.
      abstract def discard(id : Crig::Effect::EffectId) : Nil

      # Replaces the recorded request with a same-family layer patch, so it reflects
      # the request the innermost handler served.
      abstract def patch(id : Crig::Effect::EffectId, kind : Crig::Effect::EffectKind) : Nil

      # Whether streamed items are wanted verbatim (`#event`).
      abstract def keep_events? : Bool

      # One streamed item of `id`.
      abstract def event(
        id : Crig::Effect::EffectId,
        item : Crig::Streaming::Item(Crig::Streaming::StreamEvent),
      ) : Nil

      # Who the streamed reply of `id` is from, before its first item, when
      # `#keep_events?` says so.
      abstract def origin(id : Crig::Effect::EffectId, origin : Crig::Completion::Origin) : Nil

      # An error item at its original position in a kept stream. Unlike the folded
      # outcome, this includes errors after an earlier terminal item.
      def stream_error(id : Crig::Effect::EffectId, error : Crig::ErrorReport) : Nil
      end

      # Explicitly published tool output, delivered before `#resolve`. A driver
      # snapshots it without consuming the caller's published context.
      abstract def tool_output(id : Crig::Effect::EffectId, output : Crig::Tool::ToolResultContext) : Nil

      # The outcome of `id`.
      abstract def resolve(
        id : Crig::Effect::EffectId,
        outcome : Crig::Effect::Outcome | Crig::ErrorReport,
      ) : Nil
    end
  end
end
