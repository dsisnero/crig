require "json"

module Crig
  module Completion
    # A model label a runtime resolves to a live handle (upstream
    # `completion::ModelRef`, #2419). It persists as a bare string and compares
    # by that label; equality says nothing about which provider a runtime would
    # resolve it to, which is that runtime's responsibility.
    #
    # The Rust type wraps an `Arc<str>` for cheap clones. Crystal holds the
    # `String` directly — the GC already shares immutable strings, and a
    # refcounted wrapper would add nothing observable (documented divergence).
    struct ModelRef
      include Comparable(ModelRef)

      getter label : String

      def initialize(@label : String)
      end

      def self.from(label : String) : self
        new(label)
      end

      def self.from(label : ModelRef) : self
        label
      end

      # The label as a string.
      def as_str : String
        @label
      end

      def to_s(io : IO) : Nil
        io << @label
      end

      def ==(other : self) : Bool
        @label == other.label
      end

      def ==(other : String) : Bool
        @label == other
      end

      def hash(hasher)
        @label.hash(hasher)
      end

      def <=>(other : self) : Int32
        @label <=> other.label
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(@label)
      end

      # `JSON::Serializable` reads a nested label through `new(pull)`.
      def self.new(pull : JSON::PullParser) : self
        new(pull.read_string)
      end

      def self.from_json(string : String) : self
        new(JSON.parse(string).as_s)
      end

      def self.from_json(pull : JSON::PullParser) : self
        new(pull.read_string)
      end
    end
  end
end
