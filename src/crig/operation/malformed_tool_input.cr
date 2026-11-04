module Crig
  module Operation
    # The payload of a tool block the provider declared complete whose input is
    # not valid JSON (upstream `error::MalformedToolInput`, #2538).
    #
    # It is a value, not a failure: the failure it belongs to is
    # `Crig::ProviderError.malformed_tool_input`, which carries it as its
    # `malformed_input` and renders it in the report's structured detail.
    # Crystal's `Exception` owns `#message`, so the tool's name is `tool_name`
    # and the parser's reason is `detail` (documented divergence).
    struct MalformedToolInput
      getter tool_name : String
      getter call_id : String
      # The argument text the reply accumulated, verbatim.
      getter raw : String
      # What the JSON parser said.
      getter detail : String

      def initialize(@tool_name : String, @call_id : String, @raw : String, @detail : String)
      end
    end
  end
end
