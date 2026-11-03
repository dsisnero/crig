module Crig
  module Wire
    # A request the operation or wire rejected before it was encoded (upstream
    # `ProviderError::Request`, #2538). The Crystal expression of the upstream
    # request failure until the Phase 4 error unification — one of the
    # stand-ins that phase's "Deferred into this phase" list in `plans/v43.md`
    # must retire; it always reports as a request failure and never retries.
    class RequestError < Exception
      # Why the request was rejected.
      getter reason : String

      def initialize(@reason : String)
        super("RequestError: #{@reason}")
      end
    end
  end
end
