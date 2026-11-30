require "./fingerprint"

module Crig::Completion
  # One verbatim provider item and the canonical form's fingerprint at decode.
  struct Native
    include JSON::Serializable

    getter item : JSON::Any
    getter fingerprint : Fingerprint

    def initialize(@item : JSON::Any, @fingerprint : Fingerprint)
    end

    # Unreadable stored metadata falls back to the canonical block, as in the
    # pin's native::lenient. Concrete block slots use this when loading history.
    def self.lenient(value : JSON::Any) : self?
      lenient(value.to_json)
    end

    def self.lenient(raw : String) : self?
      return if raw == "null"
      from_json(raw)
    rescue JSON::ParseException
      nil
    end
  end
end
