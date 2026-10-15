module Crig
  module Wire
    # Credential whose rendering and serialized form contain only
    # `[redacted]` (upstream #2613, #2546). Equality compares the stored
    # value; `expose` returns it unredacted. Deserializing `[redacted]`
    # produces an empty credential: callers must supply credentials again
    # after reloading serialized configuration.
    struct Secret
      # Redaction sentinel, deserialized as an empty credential.
      REDACTED = "[redacted]"

      @value : String

      def initialize(@value : String = "")
      end

      def self.from(value : String) : self
        new(value)
      end

      # The credential itself. Every call site is a place a secret can leak.
      def expose : String
        @value
      end

      # Whether no credential was supplied.
      def empty? : Bool
        @value.empty?
      end

      def self.new(pull : JSON::PullParser) : self
        value = pull.read_string
        new(value == REDACTED ? "" : value)
      end

      def self.from_json(string : String) : self
        new(JSON::PullParser.new(string))
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(REDACTED)
      end

      def inspect(io : IO) : Nil
        io << REDACTED
      end

      def to_s(io : IO) : Nil
        io << REDACTED
      end

      def ==(other : self) : Bool
        @value == other.@value
      end

      def hash(hasher)
        @value.hash(hasher)
      end
    end
  end
end
