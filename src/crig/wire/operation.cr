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
    end

    # The event type of an operation whose decoders write their own events but
    # which emits none of its own (upstream `std::convert::Infallible`). No
    # value of it can exist.
    module Infallible
    end
  end
end
