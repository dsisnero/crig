require "json"

module Crig
  module Effect
    # A tool call as a typed request (upstream `effect::ToolCallRequest`, #2538):
    # the name the model calls by and the raw JSON arguments it produced.
    #
    # The context the tool runs with is not part of the request: it travels beside
    # the dispatch, attached by the driver to the handler's sink
    # (`Dispatch#scope`), and what the tool publishes comes back the same way
    # (`Tool::PublishedContext`).
    struct ToolCallRequest
      include JSON::Serializable

      # The tool's name, as the model calls it.
      getter name : String
      # The arguments as the JSON text the provider sent.
      getter args : String

      def initialize(@name : String, @args : String)
      end
    end
  end
end
