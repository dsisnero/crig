module Crig
  module Completion
    # The service that issued reasoning: the descriptor name of the wire that
    # decoded it (`"anthropic"`), or the model vendor where a gateway relays
    # several (`"openrouter/openai"`). Mirrors upstream `Issuer`.
    #
    # An issuer ending in `/` names a family: it accepts every issuer under
    # it, so `openrouter/` accepts `openrouter/openai`.
    struct Issuer
      getter name : String

      def initialize(@name : String)
      end

      def as_str : String
        @name
      end

      # Whether a value `issued` by that issuer may be opened by this one:
      # the same issuer, or a family `issued` belongs to.
      def accepts(issued : Issuer) : Bool
        @name == issued.name || (@name.ends_with?('/') && issued.name.starts_with?(@name))
      end

      def to_s(io : IO) : Nil
        io << @name
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(@name)
      end

      def self.from_json(string : String) : self
        new(JSON.parse(string).as_s)
      end

      def self.from_json(pull : JSON::PullParser) : self
        new(pull.read_string)
      end

      def ==(other : self) : Bool
        @name == other.name
      end

      def hash(hasher)
        @name.hash(hasher)
      end
    end
  end
end
