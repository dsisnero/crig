require "./folded"
require "./observed"
require "./reply"
require "./stream_tap"

module Crig
  module Serve
    # A reply's stream as an observer sees it (upstream's `poll_fn` in
    # `Reply::observed`): every item the consumer pulls is recorded once, the
    # answer a terminal carries is recorded *with* that item, and the fold a
    # layer's tap reads is written as the answer arrives. Nothing here changes
    # what the consumer reads, a failure included — it is raised exactly as it
    # arrived.
    #
    # A stream that ends without an answer is truncated, and the truncation is
    # recorded as the answer; a consumer that stops early never reaches it.
    class ObservedStream
      include Iterator(Crig::Streaming::Relayed)

      def initialize(
        @events : Iterator(Crig::Streaming::Relayed),
        @seen : Observed?,
        @folded : Folded?,
        @streaming : Bool,
        @original : Crig::Effect::Outcome?,
      )
        @tap = StreamTap.new
        @finished = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        event = pull
        if event.is_a?(Iterator::Stop)
          finish
          return event
        end

        answer = @finished ? nil : @tap.observe(event)
        record(event, answer)
        if answer
          @finished = true
          @folded.try(&.write(answer))
        end
        event
      end

      # One pull, with the failure it may raise recorded first: the report *is*
      # the answer a failure carries.
      private def pull : Crig::Streaming::Relayed | Iterator::Stop
        @events.next
      rescue error : Crig::ProviderError
        failed(error.report)
        raise error
      rescue error : Exception
        failed(Crig::Serve.internal_report(error))
        raise error
      end

      # A terminal item carries the answer the consumer folds. A completed reply's
      # own response stands in for the re-emitted one, so an outcome-only replay
      # keeps what the re-emission cannot express.
      private def record(
        event : Crig::Streaming::Relayed,
        answer : Crig::Effect::Outcome | Crig::ErrorReport?,
      ) : Nil
        seen = @seen
        return unless seen

        recorded = answer.try { |value| event.kind.done? ? (@original || value) : value }
        if @streaming
          seen.item(event, recorded)
        elsif recorded
          seen.outcome(recorded)
        end
      end

      private def failed(report : Crig::ErrorReport) : Nil
        seen = @seen
        if seen
          if @streaming
            seen.item(report, report)
          else
            seen.outcome(report)
          end
        end
        @finished = true
        @folded.try(&.write(report))
      end

      private def finish : Nil
        return if @finished

        @finished = true
        report = Crig::Serve.stream_truncated
        @seen.try(&.outcome(report))
        @folded.try(&.write(report))
      end

      # The consumer stopped pulling before an answer arrived: upstream's `Drop`
      # reports the cancellation, and the inner stream is told too so a writer
      # blocked on its next item ends. `Reply#consume`'s `ensure` is the
      # deterministic path here (Crystal has no destructors); the GC finalizer is
      # the last resort, and `Reply#close` the direct one.
      def close : Nil
        return if @finished

        @finished = true
        @seen.try(&.abandon)
        events = @events
        events.close if events.responds_to?(:close)
      end

      def finalize
        close
      end
    end
  end
end
