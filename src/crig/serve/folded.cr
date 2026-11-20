require "../effect/outcome"
require "../error_report"

module Crig
  module Serve
    # The fold a layer's tap already produced (upstream's crate-private
    # `Folded`, `Arc<Mutex<Option<Result<Outcome, ErrorReport>>>>`, #2538).
    #
    # A layer and the reply at its inner boundary read one answer through one
    # shared slot; each outer boundary gets its own, because a verdict can change
    # that view. It is a reference rather than a value, so every reader upstream
    # would share an `Arc` with shares this object, and a verdict written deep in
    # the layers is visible to the reply that folds outside them.
    class Folded
      @answer : Crig::Effect::Outcome | Crig::ErrorReport?

      def initialize
        @answer = nil
      end

      # Write the answer the tap folded: the response the stream ended with, or
      # the failure it raised. A later write replaces an earlier one that no
      # reader took, as upstream's slot assignment does.
      def write(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Nil
        @answer = answer
      end

      # Take the answer once, as upstream's `Mutex` take does: the reader that
      # consumed it leaves the slot empty, so one answer is read once.
      def take : Crig::Effect::Outcome | Crig::ErrorReport?
        answer = @answer
        @answer = nil
        answer
      end
    end
  end
end
