require "./observe"

module Crig
  module Serve
    # The observation of one dispatch (upstream `Observed`): the observer, and
    # whether it has been told the answer yet. A dispatch installs one, a layer
    # chain moves it inward, and a reply tells it once — the first path to an
    # answer wins, and nothing after it is a second answer.
    class Observed
      getter observer : Observe
      @told : Bool

      def initialize(@observer : Observe)
        @told = false
      end

      # Tell the observer the answer, unless it already has one.
      def outcome(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Nil
        return if @told

        @told = true
        @observer.outcome(answer)
      end

      # Tell the observer one stream item with its first answer, if any. The
      # answer is told once; the items around it keep being recorded.
      def item(
        item : Crig::Streaming::Relayed | Crig::ErrorReport,
        answer : (Crig::Effect::Outcome | Crig::ErrorReport)?,
      ) : Nil
        first = @told ? nil : answer
        # A named `.nil?` test, never `if first`: `Outcome` is a struct, and this
        # compiler's codegen aborts on a condition that tests a nilable one
        # directly (`plans/parity/reference/porting-gotchas.md`).
        @told = true unless first.nil?
        @observer.stream_item(item, first)
      end

      # Mark the dispatch answered without telling the observer: a layer that
      # decided it explained the verdict itself (`Observe#discard`).
      def told! : Nil
        @told = true
      end

      # The consumer is gone before an answer arrived: upstream's `Drop` reports
      # the cancellation. `Reply#consume` is the scoped form (its `ensure` closes
      # the stream, which abandons this), `#abandon` the direct path, and the GC
      # finalizer the last resort for a value dropped outside any scope.
      def abandon : Nil
        outcome(Crig::Serve.cancelled)
      end

      def finalize
        abandon
      end
    end
  end
end
