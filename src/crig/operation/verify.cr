require "../wire/operation"
require "../wire/call"
require "./whole"

module Crig
  module Operation
    # The provider accepted the configured credentials (upstream `()`'s
    # Crystal spelling): a unit answer, since the status was the question.
    struct Verified
    end

    # Checking that a provider accepts the credentials it was configured with
    # (upstream `operation::Verify`, #2538): the request is empty, the reply
    # body is not interpreted, and the response is the unit the status stands
    # for.
    class Verify < Crig::Wire::Operation
      alias Request = Nil
      alias Event = Crig::Wire::Infallible
      alias End = Verified
      alias Response = Verified
      alias Fold = Whole(Verify)

      def fold(_request : Request, _call : Crig::Wire::Call) : Fold
        Fold.new
      end
    end
  end
end
