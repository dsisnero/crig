module Crig
  module Operation
    # A closed tool call whose accumulated arguments do not parse (upstream
    # `ProviderError::MalformedToolInput`, #2538).
    #
    # Crystal's `Exception` owns `#message`, so the tool's name is `tool_name`
    # and the parser's reason is `detail` (documented divergence). The
    # Phase 4 unified operation error replaces this exception.
    class MalformedToolInput < Exception
      getter tool_name : String
      getter call_id : String
      # The argument text the reply accumulated, verbatim.
      getter raw : String
      # What the JSON parser said.
      getter detail : String

      def initialize(@tool_name : String, @call_id : String, @raw : String, @detail : String)
        super("tool call #{@tool_name} (#{@call_id}) sent arguments that do not parse: #{@detail}")
      end
    end
  end
end
