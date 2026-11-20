module Crig
  module Serve
    # The receiver of an external answer is gone before it arrived (upstream
    # `serve::SinkClosed`): a responder learns its answer was discarded rather than
    # delivered.
    class SinkClosed < Exception
      def initialize
        super("the dispatch's consumer is gone")
      end
    end

    # What a responder hands an answer to (upstream's answer future, spelled as a
    # slot because Crystal has no futures).
    #
    # One answer, taken once. The receiving side may give up (`close`), which tells
    # the responder; the responding side may vanish without answering
    # (`Resolver#abandon`, or the `ensure` in `Serve.answer` when its block ends
    # unanswered), which leaves the established failure for the reader rather than
    # an empty answer.
    class Answer
      @value : (Crig::Effect::Outcome | Crig::ErrorReport)?
      @taken : Bool
      @dropped : Bool
      @closed : Bool

      def initialize
        @value = nil
        @taken = false
        @dropped = false
        @closed = false
      end

      # Whether an answer has arrived and nobody took it yet.
      def available? : Bool
        !@taken && !@value.nil?
      end

      # Whether the receiving side stopped waiting.
      def closed? : Bool
        @closed
      end

      # The receiving side stops waiting: no answer will be taken from here.
      def close : Nil
        @closed = true
      end

      # The answer, taken once; nil while none has arrived. A responder that
      # vanished without answering leaves its failure here instead of nothing.
      def take : (Crig::Effect::Outcome | Crig::ErrorReport)?
        return if @taken

        @taken = true
        if value = @value
          return value
        end
        return unless @dropped

        Crig::ErrorReport.new(
          Crig::ErrorKind::Internal,
          "the handler dropped its outcome sink without answering",
          retryable: false,
        )
      end

      # The responder's write. Answers whether the receiving side still waits: a
      # late answer is refused and nothing is stored.
      def deliver(value : Crig::Effect::Outcome | Crig::ErrorReport) : Bool
        return false if @closed || @taken

        @value = value
        true
      end

      # The responder is gone without answering.
      def abandon : Nil
        @dropped = true
      end
    end
  end
end
