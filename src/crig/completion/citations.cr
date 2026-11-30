require "./citation"
require "./native/fingerprint"

module Crig::Completion
  # Stored citations are bound to the text's fingerprint, independently of native replay.
  struct Citations
    include JSON::Serializable
    getter fingerprint : Fingerprint
    getter list : Array(Citation)

    def initialize(@fingerprint : Fingerprint, @list : Array(Citation))
    end

    def self.lenient(value : String) : self?
      return if value == "null"
      from_json(value)
    rescue JSON::Error | TypeCastError | KeyError | ArgumentError | OverflowError
      nil
    end
  end
end
