module Crig
  module Operation
    # The provider named two tool calls of one reply with the same id
    # (upstream `ProviderError::DuplicateCallId`, #2538).
    #
    # Replaying a reply that carries one id twice is ambiguous, so the writer
    # refuses the second call before it opens. The Phase 4 unified operation
    # error replaces this exception.
    class DuplicateCallId < Exception
      getter call_id : String

      def initialize(@call_id : String)
        super("ResponseError: the provider named two tool calls `#{@call_id}`")
      end
    end
  end
end
