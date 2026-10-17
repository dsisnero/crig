module Crig
  module Wire
    # One reply's state for an operation (upstream `wire::Fold`, #2538).
    #
    # Crystal has no traits, so a fold is a structural contract rather than a
    # base class: it responds to `absorb(event)` (absorb one event the
    # consumer is about to see) and `finish(end_value, reply)` (the response,
    # from the events absorbed, the provider's end, and what the driver
    # learned about the reply). A concrete fold includes this marker to
    # declare the intent.
    module Fold
      # Close every part a writer left open when the reply ends (upstream
      # `reply::Closing`). A fold without open parts closes nothing.
      def close(items) : Nil
      end
    end
  end
end
