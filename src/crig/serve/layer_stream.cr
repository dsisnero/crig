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
    #
    # A stream that ends without a terminal record is **truncated**: the verdict
    # runs on the truncation the observer folded, and the consumer reads it once.
    # The exhausted stream is never polled again (upstream's `.fuse()`), so a
    # second read ends the reply instead of manufacturing another failure.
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
        @ended = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        return Iterator::Stop::INSTANCE if @ended

        event =
          begin
            @events.next
          rescue error : Crig::ProviderError
            # A streamed failure is the fold's answer, so the verdict runs on it
            # before the consumer sees it; keeping it re-raises it unchanged.
            @ended = true
            decide(error.report)
            raise error
          end

        if event.is_a?(Iterator::Stop)
          @ended = true
          # The inner stream ran out. If no answer was folded it ended without a
          # terminal record: the observer folded the truncation, the verdict runs
          # on it, and the consumer reads it once.
          if answer = folded_answer
            # A verdict that replaces the answer raises its failure here; one
            # that keeps it leaves the truncation the consumer reads.
            decide(answer)
            raise Crig::ProviderError.relayed(Crig::Serve.stream_truncated)
          end
          return event
        end

        if answer = folded_answer
          decide(answer)
        end
        event
      end

      # Take the answer the fold wrote, once, unless a verdict was already taken.
      private def folded_answer : (Crig::Effect::Outcome | Crig::ErrorReport)?
        return if @decided

        @folded.take
      end

      # Run the layer's verdict once on `answer`. A verdict that replaces the
      # answer ends the stream with that failure; keeping it leaves the events as
      # the handler published them.
      private def decide(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Nil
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
