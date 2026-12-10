require "../completion/native/origin"
require "../effect/effect_kind"
require "../effect/outcome"
require "../error_report"
require "../observe/adapter_context"
require "../streaming/event"
require "../streaming/relayed"

module Crig
  module Serve
    # What a run records about a dispatch (upstream `serve::Observe`, #2538).
    #
    # A host implements it to watch what a handler did: the answer it gave, the
    # events of a streamed reply when they are wanted verbatim, and the two
    # verdicts a layer takes on the dispatch's behalf. An observer is told one
    # answer, once (`Observed` holds that rule), and it outlives the reply when the
    # reply streams.
    #
    # A stream item is a `Streaming::Relayed` or the report of the failure that
    # ended the stream: upstream's `Result<Relayed, ErrorReport>`, stated as a
    # union here because a relayed failure is raised rather than stored.
    abstract class Observe
      # The provider witness this observer watches under, independently of
      # recording. A dispatch uses it unless a caller supplied its own context.
      def adapter_context : Crig::Observe::AdapterContext?
        nil
      end

      # The completed handler answer, or the fold of a streaming handler's
      # events. A resolved response retains content that has no stream block of
      # its own, such as an image.
      abstract def outcome(outcome : Crig::Effect::Outcome | Crig::ErrorReport) : Nil

      # Whether streamed items are wanted verbatim (`#event`).
      abstract def keep_events? : Bool

      # One item pulled from the original handler stream. This is recording
      # evidence, not acknowledgement that a consumer received the item.
      abstract def event(item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : Nil

      # Who a streamed reply is from, before its first item. Required, so a
      # recording observer cannot drop it: a replayed stream cut short needs it
      # to know its origin.
      abstract def origin(origin : Crig::Completion::Origin) : Nil

      # A failure in a kept stream.
      def stream_error(error : Crig::ErrorReport) : Nil
      end

      # Observe one stream item together with its first folded answer, if any: the
      # item and the answer it carries are one observation boundary.
      def stream_item(
        item : Crig::Streaming::Relayed | Crig::ErrorReport,
        answer : (Crig::Effect::Outcome | Crig::ErrorReport)?,
      ) : Nil
        if keep_events?
          case item
          when Crig::Streaming::Relayed
            # Named `.nil?` tests, never `if x = …`: `item.origin` and
            # `item.item` are nilable structs, and a condition testing one
            # directly aborts this compiler's codegen
            # (`plans/parity/reference/porting-gotchas.md`).
            relayed = item.origin
            if relayed.nil?
              held = item.item
              event(held) unless held.nil?
            else
              origin(relayed)
            end
          when Crig::ErrorReport
            stream_error(item)
          end
        end
        unless answer.nil?
          outcome(answer)
        end
      end

      # The dispatch was decided before any handler served it, by the layer
      # named: the record it opened is forgotten.
      abstract def discard(layer : String) : Nil

      # The layer named serves `kind` in place of the effect that began (same
      # family): the record's request is what the innermost handler served.
      abstract def patch(kind : Crig::Effect::EffectKind) : Nil
    end
  end
end
