require "../error_kind"
require "../error_report"
require "../streaming/relayed"
require "./dispatch"
require "./folded"
require "./intercept"

module Crig
  module Serve
    # A streamed reply as a layer's verdict sees it (upstream's streamed branch
    # of `Layer::serve`): the events flow as the inner handler published them, and
    # the layer's `after` runs when the fold arrives — the answer the record
    # stores.
    #
    # The events were already delivered by then, so a verdict that keeps the
    # answer changes nothing, and one that replaces it can only replace it with a
    # failure, which the consumer reads after the events. A replacement *answer* is
    # an `internal` failure naming the layer, which is upstream's rule stated where
    # the port's streams raise.
    class LayerStream
      include Iterator(Crig::Streaming::Relayed)

      def initialize(
        @events : Iterator(Crig::Streaming::Relayed),
        @intercept : Intercept,
        @id : Crig::Effect::EffectId,
        @kind : Crig::Effect::EffectKind,
        @folded : Folded,
        @dispatch : Dispatch,
      )
        @decided = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        event = @events.next
        return event if event.is_a?(Iterator::Stop)

        decide
        event
      end

      # Run the layer's verdict once, when the answer it decides on has arrived.
      # A verdict that replaces the answer ends the stream with that failure.
      private def decide : Nil
        return if @decided

        answer = @folded.take
        return if answer.nil?

        @decided = true
        verdict = @intercept.after(@id, @kind, answer)
        case verdict.kind
        in .keep?
          # The consumer keeps reading what the handler published.
        in .replace?
          name = @intercept.name
          @dispatch.replacement!(name)
          replacement = verdict.replacement
          if replacement.is_a?(Crig::ErrorReport)
            raise Crig::ProviderError.relayed(replacement)
          end

          raise Crig::ProviderError.relayed(
            Crig::ErrorReport.new(
              Crig::ErrorKind::Internal,
              "layer `#{name}`: cannot replace a streamed answer already delivered; " \
              "replace with an error, or decide before",
              retryable: false,
            ),
          )
        end
      end
    end
  end
end
