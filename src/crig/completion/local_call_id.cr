require "uuid"

module Crig::Completion
  # A rig-issued v4 UUID; storage validates a UUID instead of an arbitrary string.
  struct LocalCallId
    include Comparable(LocalCallId)
    getter value : UUID

    private def initialize(@value : UUID)
    end

    def self.new : self
      new(UUID.random)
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
      json.string(to_s)
    end

    def self.new(pull : JSON::PullParser) : self
      new(UUID.new(pull.read_string))
    end

    def self.from_json(json : String) : self
      new(JSON::PullParser.new(json))
    end
  end
end
