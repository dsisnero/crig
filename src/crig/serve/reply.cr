require "../effect/outcome"
require "../error_kind"
require "../error_report"
require "../provider_error"
require "../streaming/relayed"
require "./folded"
require "./observed"
require "./observed_stream"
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

    # The report of a failure that carries none — a decode stand-in, say. Upstream
    # cannot meet one (its stream items are reports already); the classification
    # is the `internal` one an adapter ending states for an unknown failure.
    def self.internal_report(error : Exception) : Crig::ErrorReport
      Crig::ErrorReport.new(
        Crig::ErrorKind::Internal,
        error.message || error.class.name,
        source_chain: Crig::ErrorReport.source_chain(error.cause),
      )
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
    # pulled (see `Streaming::RelayedIterator`), so the stream arm carries only
    # `Relayed` items — the events, then the response its origin folded — and the
    # only stored failure is the unary arm's report. Folding turns whatever a
    # stream raised into the report a caller reads, so both arms answer one
    # vocabulary, and a caller never has to tell an error item from an event.
    #
    # Upstream's `into_stream` — an answer re-emitted as its events — is
    # `Operation::Completion.events_of`, so a handler may answer a streaming
    # dispatch with a completed response. What this file still lacks is the
    # *writing* direction: `Reply.written`'s `StreamWriter` (a generator fiber
    # over an unbuffered channel) is Phase 12's next slice, per the dated
    # *Packaging decisions* in `plans/v43.md`.
    struct Reply
      # The unary arm: a completed answer, or the report of a setup failure. Nil
      # on the stream arm.
      getter answer : Crig::Effect::Outcome | Crig::ErrorReport?
      # The stream arm: the reply's items, ending with the response its origin
      # folded. Nil on the unary arm.
      getter events : Crig::Streaming::RelayStream?

      private def initialize(
        @answer : Crig::Effect::Outcome | Crig::ErrorReport? = nil,
        @events : Crig::Streaming::RelayStream? = nil,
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

      # An answer as the unary arm holds it, outcome or failure (upstream's
      # `Reply::Outcome(Result)`), which is what a layer re-answers with.
      def self.answered(answer : Crig::Effect::Outcome | Crig::ErrorReport) : self
        new(answer: answer)
      end

      # Events, including any frames after the first terminal record (upstream
      # `Reply::Stream`). A typed driver stream reaches this arm through
      # `Streaming::Streamed#into_relay`. The stream is boxed in
      # `Streaming::RelayStream`, which forwards every item, failure and `close`
      # unchanged: **a language-forced divergence from upstream's "hand the
      # stream on as it is"**, because a virtual `Iterator(Relayed)#next` called
      # from inside one of its own implementers crashes Crystal 1.22.3's codegen
      # (`plans/parity/reference/porting-gotchas.md`).
      def self.stream(events : Iterator(Crig::Streaming::Relayed)) : self
        new(events: Crig::Streaming::RelayStream.new(
          Crig::Streaming::RelayPulls.of(events),
          Crig::Streaming::RelayPulls.closer(events),
        ))
      end

      # A stream that is already boxed: no second wrapper.
      def self.stream(events : Crig::Streaming::RelayStream) : self
        new(events: events)
      end

      # Whether this reply is an owned stream.
      def stream? : Bool
        !@events.nil?
      end

      # The consumer stopped pulling (upstream's `Drop` on the stream value): end
      # the reply's stream where it can be ended, so a written reply's writing
      # fiber stops and an observed stream reports the cancellation. A stream the
      # port cannot end is left alone, which is what dropping it would do anyway.
      def close : Nil
        @events.try(&.close)
      end

      # Consume this reply's stream inside a scope: the reply is closed when the
      # block leaves — by `return`, by `break`, or by a raise — which is upstream's
      # `Drop` stated where Crystal can guarantee it. Crystal has no destructors, so
      # `ensure` is the deterministic mechanism: a caller that uses this never has to
      # remember `#close`, and the GC finalizer stays the last-resort fallback for a
      # value abandoned without one.
      def consume(& : Iterator(Crig::Streaming::Relayed) ->) : Nil
        stream = into_stream
        begin
          yield stream
        ensure
          close
        end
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
        else
          unary_answer
        end
      end

      # This reply as the events a streaming consumer reads (upstream
      # `Reply::into_stream`). A stream arm is delivered through
      # `Streaming::RelayStream` (see `Reply.stream`: a language-forced wrapper,
      # not a rewrite — items, failures and `close` cross unchanged), a completion
      # is re-emitted as its origin, its events and its response, and anything
      # else (another family's answer, or a failure) is a stream that answers by
      # failing: upstream yields one `Err` item where the port's relays raise.
      def into_stream : Crig::Streaming::RelayStream
        if events = @events
          return events
        end

        answer = unary_answer
        response = completion_of(answer)
        # A named `.nil?` test, never `if response = …`: a completion response is
        # a struct, and a condition testing a nilable one directly aborts this
        # compiler's codegen (`plans/parity/reference/porting-gotchas.md`).
        unless response.nil?
          return reemitted(response)
        end

        refused = RefusedStream.new(Crig::ProviderError.relayed(wrong_stream_answer(answer)))
        Crig::Streaming::RelayStream.new(Crig::Streaming::RelayPulls.of(refused))
      end

      # The step a handler's answer runs through before the driver sees it
      # (upstream's private `observed`).
      #
      # A unary answer is told to the observer once and returned unchanged. A
      # streaming dispatch becomes a stream, with or without an observer. A reply
      # with a tap to feed or a fold to write is wrapped, so every item the
      # consumer pulls is the item observed — and the fold a layer reads is
      # written as the answer arrives.
      def observed(streaming : Bool, seen : Observed?, folded : Folded? = nil) : self
        unless streaming
          if answer = @answer
            seen.try(&.outcome(answer))
            return self
          end
        end

        if seen.nil? && folded.nil?
          return streaming ? Reply.stream(into_stream) : self
        end

        observed = ObservedStream.new(into_stream, seen, folded, streaming, original_completion)
        Reply.stream(Crig::Streaming::RelayStream.new(
          -> : Crig::Streaming::Relayed? do
            value = observed.next_item
            value.is_a?(Iterator::Stop) ? nil : value
          end,
          -> { observed.close },
        ))
      end

      # The fold: pull the stream's relays until one answers, and hand back that
      # answer. A pull that fails *is* the answer, because a relay raises its
      # in-band failure, so a failure is reported the way a terminal is.
      private def fold_stream(
        events : Crig::Streaming::RelayStream,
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
          # A named `.nil?` test, never `return outcome if outcome`: `Outcome` is
          # a struct, and a condition testing a nilable one directly aborts this
          # compiler's codegen (`plans/parity/reference/porting-gotchas.md`).
          return outcome unless outcome.nil?
        end
        Crig::Serve.stream_truncated
      rescue error : Crig::ProviderError
        error.report
      rescue error : Exception
        internal_report(error)
      end

      # The unary arm's answer, which `into_outcome` and `into_stream` both start
      # from.
      private def unary_answer : Crig::Effect::Outcome | Crig::ErrorReport
        answer = @answer
        raise ArgumentError.new("a reply is an answer or a stream") if answer.nil?

        answer
      end

      # The completion an answer carries, when it carries one: only a completion
      # has events to replay.
      private def completion_of(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Crig::Completion::CompletionResponse(JSON::Any)?
        return unless answer.is_a?(Crig::Effect::Outcome)

        answer.completion
      end

      # A completion replayed as the stream it came from: its origin, its events,
      # then the response the consumer folds. The origin goes first so a replay
      # cut short still knows where it is from (upstream `Reply::into_stream`).
      private def reemitted(response : Crig::Completion::CompletionResponse(JSON::Any)) : Crig::Streaming::RelayStream
        items = [] of Crig::Streaming::Relayed
        items << Crig::Streaming::Relayed.origin(response.origin)
        Crig::Operation::Completion.events_of(response).each do |item|
          items << Crig::Streaming::Relayed.item(item)
        end
        items << Crig::Streaming::Relayed.done(response)
        Crig::Streaming::RelayStream.new(Crig::Streaming::RelayPulls.of(items.each))
      end

      # The failure a reply that cannot be replayed as events answers with
      # (upstream `wrong_stream_answer`); a reply that already failed keeps its
      # own report.
      private def wrong_stream_answer(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Crig::ErrorReport
        return answer if answer.is_a?(Crig::ErrorReport)

        Crig::ErrorReport.new(
          Crig::ErrorKind::Internal,
          "a streaming dispatch was answered with a #{answer.family.name} outcome",
        )
      end

      # The completion this reply answers with unchanged, when it is a completed
      # completion: what an outcome-only replay records in place of the response
      # its events fold into.
      private def original_completion : Crig::Effect::Outcome?
        answer = @answer
        return unless answer.is_a?(Crig::Effect::Outcome)

        response = answer.completion
        response.nil? ? nil : Crig::Effect::Outcome.completion(response)
      end

      # A stream that raised something which is not a provider failure: the port
      # raises a relayed failure as its report, so this is a failure no report
      # covers. Upstream cannot reach it (its items are reports already).
      private def internal_report(error : Exception) : Crig::ErrorReport
        Crig::Serve.internal_report(error)
      end
    end
  end
end
