require "./key_parts"

module Crig
  module Effect
    # The wire key a handler is registered under (upstream
    # `effect::HandlerKey`, #2538): a transparent string, so a stored or
    # recorded key is exactly the text a host chose. Its grammar is read through
    # `#parts`; nothing here validates that a handler exists.
    struct HandlerKey
      include Comparable(HandlerKey)

      getter raw : String

      def initialize(@raw : String)
      end

      def self.from(key : String) : self
        new(key)
      end

      # The key as a string.
      def as_str : String
        @raw
      end

      # The key read by its grammar.
      def parts : KeyParts
        KeyParts.parse(@raw)
      end

      def to_s(io : IO) : Nil
        io << @raw
      end

      def inspect(io : IO) : Nil
        io << "HandlerKey(" << @raw.inspect << ')'
      end

      def ==(other : self) : Bool
        @raw == other.raw
      end

      def ==(other : String) : Bool
        @raw == other
      end

      def hash(hasher)
        @raw.hash(hasher)
      end

      def <=>(other : self) : Int32
        @raw <=> other.raw
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(@raw)
      end

      def self.new(pull : JSON::PullParser) : self
        new(pull.read_string)
      end

      def self.from_json(string : String) : self
        new(JSON.parse(string).as_s)
      end
    end
  end
end
