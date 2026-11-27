require "json"

module Crig::Completion
  # The wire format that produced a turn, serialized as its name.
  struct Api
    getter name : String

    def initialize(@name : String)
    end

    def self.from_static(name : String) : self
      new(name)
    end

    def as_str : String
      @name
    end

    def to_s(io : IO) : Nil
      io << @name
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(@name)
    end

    def self.new(pull : JSON::PullParser) : self
      new(pull.read_string)
    end

    def_equals_and_hash @name
  end
end
