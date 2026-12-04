require "./empty_call_id"

module Crig::Completion
  # The provider's single non-empty correlator; output-item ids stay native.
  class ProviderCallId
    include Comparable(ProviderCallId)
    getter value : String

    private def initialize(@value : String)
    end

    def self.new(value : String) : self?
      return if value.empty?
      allocate.tap(&.initialize(value))
    end

    def as_str : String
      @value
    end

    def to_s(io : IO) : Nil
      io << @value
    end

    def <=>(other : self) : Int32
      @value <=> other.value
    end

    def hash(hasher)
      @value.hash(hasher)
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(@value)
    end

    def self.new(pull : JSON::PullParser) : self
      new(pull.read_string) || raise EmptyCallId.new
    end

    def self.from_json(json : String) : self
      new(JSON::PullParser.new(json))
    end
  end
end
