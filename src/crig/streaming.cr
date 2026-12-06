require "json"
require "./streaming/delivered"

module Crig
  module Streaming
    # A tool call's argument JSON read as far as it goes, for display
    # (upstream `streaming::parse_partial_arguments`). The fragments one call
    # streamed, joined, are the JSON its end states; only those arguments are
    # validated and executed.
    def self.parse_partial_arguments(text : String) : JSON::Any
      Crig::JSONUtils.parse_partial_arguments(text)
    end
  end
end
