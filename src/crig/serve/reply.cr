require "../effect/outcome"
require "../error_kind"
require "../error_report"
require "../provider_error"
require "../streaming/relayed"
require "./folded"
require "./stream_tap"

module Crig
  module Serve
    # The retryable report of a reply that ended before the provider ended it
    # (upstream `serve::stream_truncated`), which is
    # `ProviderError::Truncated`'s report. Retryability does not guarantee that a
    # subsequent attempt succeeds.
    def self.stream_truncated : Crig::ErrorReport
      Crig::ProviderError.truncated.report
    end

    # An answer, or an owned stream whose execution belongs to the driver
    # (upstream `serve::Reply`, #2538).
    #
    # Upstream's enum has two arms: `Outcome(Result<Outcome, ErrorReport>)` — a
    # completed unary answer, or the report of a setup failure — and
    # `Stream(StreamEvents)`, the reply's events.
    #
    # **How a failure sits beside a stream.** A stream's in-band failure is not a
    # stored value in the port. The relays raise a failure when the item is
    # pulled (see `Streaming::RelayIterator`), so the stream arm carries only
    # `Relayed` items — the events, then the response its origin folded — and the
    # only stored failure is the unary arm's report. Folding turns whatever a
    # stream raised into the report a caller reads, so both arms answer one
    # vocabulary, and a caller never has to tell an error item from an event.
    #
    # Upstream's `into_stream` — an answer re-emitted as its events — needs the
    # bus's completion writer (`operation::completion::events_of`), which lands
    # with the writer slice; registered in `plans/v43.md` Phase 12.
    struct Reply
      # The unary arm: a completed answer, or the report of a setup failure. Nil
      # on the stream arm.
      getter answer : Crig::Effect::Outcome | Crig::ErrorReport?
      # The stream arm: the reply's items, ending with the response its origin
      # folded. Nil on the unary arm.
      getter events : Iterator(Crig::Streaming::Relayed)?

      private def initialize(
        @answer : Crig::Effect::Outcome | Crig::ErrorReport? = nil,
        @events : Iterator(Crig::Streaming::Relayed)? = nil,
      )
      end

      # A completed unary answer (upstream `Reply::Outcome(Ok(..))`).
      def self.outcome(answer : Crig::Effect::Outcome) : self
        new(answer: answer)
      end

      # A setup failure: the handler could not produce an answer.
      def self.failure(report : Crig::ErrorReport) : self
        new(answer: report)
      end

      # Events, including any frames after the first terminal record (upstream
      # `Reply::Stream`). A relay-shaped stream is handed on unchanged; a typed
      # driver stream reaches this arm through `Streaming::Streamed#into_relay`.
      def self.stream(events : Iterator(Crig::Streaming::Relayed)) : self
        new(events: events)
      end

      # Whether this reply is an owned stream.
      def stream? : Bool
        !@events.nil?
      end

      # Fold a stream to its first outcome, or return the unary answer.
      #
      # `folded` is a layer's tap, when a layer already watches this stream: its
      # slot is read instead of folding the items here, so a verdict taken inside
      # the layers is the answer (upstream's crate-private `folded_outcome`, which
      # takes that slot; the two are one method here because Crystal has no
      # crate visibility a spec or another file could call). A stream whose tap
      # wrote no answer, and a stream whose transport ran out before its terminal
      # record, is reported as truncated.
      def into_outcome(folded : Folded? = nil) : Crig::Effect::Outcome | Crig::ErrorReport
        if events = @events
          fold_stream(events, folded)
        elsif answer = @answer
          answer
        else
          raise ArgumentError.new("a reply is an answer or a stream")
        end
      end

      # The fold: pull the stream's relays until one answers, and hand back that
      # answer. A pull that fails *is* the answer, because a relay raises its
      # in-band failure, so a failure is reported the way a terminal is.
      private def fold_stream(
        events : Iterator(Crig::Streaming::Relayed),
        folded : Folded?,
      ) : Crig::Effect::Outcome | Crig::ErrorReport
        tap = StreamTap.new
        loop do
          event = events.next
          break if event.is_a?(Iterator::Stop)

          outcome =
            if slot = folded
              slot.take
            else
              tap.observe(event)
            end
          return outcome if outcome
        end
        Crig::Serve.stream_truncated
      rescue error : Crig::ProviderError
        error.report
      rescue error : Exception
        internal_report(error)
      end

      # A stream that raised something which is not a provider failure: the port
      # raises a relayed failure as its report, so this is a failure no report
      # covers. Upstream cannot reach it (its items are reports already); the
      # classification is the same `internal` an adapter ending states for an
      # unknown failure.
      private def internal_report(error : Exception) : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::Internal,
          error.message || error.class.name,
          source_chain: Crig::ErrorReport.source_chain(error.cause),
        )
      end
    end
  end
end
