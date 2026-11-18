require "../wire/operation"
require "../wire/fold"
require "../wire/reply"

module Crig
  module Operation
    # The fold of an operation whose reply is one whole answer (upstream
    # `operation::Whole`, #2538): it has no events, and the provider's end is
    # the response.
    #
    # Upstream's `stamping` variant — a fold that writes what the driver learned
    # about the reply onto the response — is `Crig::Operation::Stamped`, which
    # states it for the responses that implement `Operation::Stamp` (the media
    # and modality replies). Crystal also requires the end and the response to be
    # the same type (upstream's blanket `Into` has no Crystal equivalent).
    class Whole(Op)
      include Crig::Wire::Fold

      # A fold that stamps nothing.
      def initialize
      end

      # A whole-answer operation has no events.
      def absorb(_event : Op::Event) : Nil
      end

      # The response, from the provider's end.
      def finish(end_value : Op::End, _reply : Crig::Wire::Reply) : Op::Response
        end_value
      end
    end
  end
end
