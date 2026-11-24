module Crig
  module Wire
    # An operation: what goes in, what comes out event by event, what ends a
    # reply, and how those fold into one response (upstream `wire::Operation`,
    # #2538). Implemented once per operation, never per provider.
    #
    # Crystal has no associated types, so an operation is a class that names
    # its parts with `alias`es, and a fold is a structural contract rather
    # than a trait:
    #
    # ```
    # class Echo < Crig::Wire::Operation
    #   alias Request = String
    #   alias Event = Crig::Wire::Infallible
    #   alias End = MyEnd
    #   alias Response = MyEnd
    #   alias Fold = Crig::Operation::Whole(Echo)
    # end
    # ```
    abstract class Operation
      # Reject a request no provider of this operation can answer. The driver
      # calls it before the request is encoded, so a rejected request reaches
      # no wire or transport. Accepts every request by default; an operation
      # that rejects one raises the unified request failure
      # (`Crig::ProviderError`, request-classified), as upstream's
      # `Operation::validate` returns a `ProviderError`.
      def validate(request : Object) : Nil
      end

      # Report anything about `request` the wire cannot honour, before it is
      # encoded (upstream `Operation::prepare`, which validates, resolves and
      # adapts in one place; the port states the check alone here, because a
      # wire's own encoding and its history adaptation are already its own).
      # Accepts every request by default; an operation that reports a refusal
      # raises the unified request failure.
      def prepare(request : Object, wire : Object) : Nil
      end
    end

    # The event type of an operation whose decoders write their own events but
    # which emits none of its own (upstream `std::convert::Infallible`). No
    # value of it can exist.
    module Infallible
    end
  end
end
