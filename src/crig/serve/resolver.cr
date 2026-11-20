require "../effect/outcome"
require "../error_report"
require "./answer"

module Crig
  module Serve
    # An answer owned by an outside responder (upstream `serve::Resolver`, #2538).
    #
    # Upstream's `deferred()` hands a responder a `Resolver` and the handler a
    # future it awaits; Crystal has no futures, so this half is what remains: the
    # responder writes once, and whoever holds the matching `Answer` reads once.
    # The awaiting half is the divergence `HandlerFuture` already records — a
    # synchronous `serve` has nothing to suspend — so a handler that cannot answer
    # within its call is driven by its host rather than suspended here.
    class Resolver
      @answer : Answer
      @done : Bool

      def initialize(@answer : Answer)
        @done = false
      end

      # Answer once. A late answer is discarded and reports closure
      # (upstream's `Result<(), SinkClosed>`).
      def resolve(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Nil
        # Upstream's `resolve` consumes the resolver, so one responder answers once.
        raise SinkClosed.new if @done
        raise SinkClosed.new unless @answer.deliver(answer)

        @done = true
      end

      # Whether the receiving side stopped waiting for this answer.
      def closed? : Bool
        @done || @answer.closed?
      end

      # The responder is gone without answering: the reader gets the established
      # failure instead of an empty answer. `Serve.answer` is the scoped form — its
      # `ensure` calls this when the block ends unanswered — and the GC finalizer is
      # the last resort for a value abandoned outside any scope.
      def abandon : Nil
        @answer.abandon unless @done
      end

      def finalize
        abandon
      end
    end

    # A responder and the slot its answer arrives in
    # (upstream `serve::deferred`). The handler side holds the `Answer`; whoever
    # answers later holds the `Resolver`.
    def self.deferred : {Resolver, Answer}
      answer = Answer.new
      {Resolver.new(answer), answer}
    end
  end
end
