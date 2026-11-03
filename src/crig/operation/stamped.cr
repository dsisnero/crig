require "../wire/fold"
require "../wire/reply"

module Crig
  module Operation
    # The fold of an operation whose whole answer carries the driver's facts
    # (upstream `operation::Whole::stamping`, #2538): the reply has no events,
    # and finishing writes the provider, the transport request id and the
    # reply document onto the response.
    #
    # Upstream seeds the fold with a stamping closure; Crystal duck-types the
    # response's `stamp`, so one fold serves every modality response that
    # carries the facts.
    class Stamped(Op)
      include Crig::Wire::Fold

      def initialize
      end

      # A whole-answer operation has no events.
      def absorb(_event : Op::Event) : Nil
      end

      # Stamp the provider's end with what the driver learned, then return it.
      def finish(end_value : Op::End, reply : Crig::Wire::Reply) : Op::Response
        end_value.stamp(reply)
        end_value
      end
    end
  end
end
