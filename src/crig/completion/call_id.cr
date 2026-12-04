require "./provider_call_id"
require "./local_call_id"

module Crig::Completion
  # One tagged identity; a call and its result copy the same value.
  struct CallId
    include Comparable(CallId)

    enum Kind
      Provider
      Local
    end

    getter kind : Kind
    getter provider : ProviderCallId?
    @local : LocalCallId?

    def initialize(@provider : ProviderCallId)
      @kind = Kind::Provider
      @local = nil
    end

    def initialize(@local : LocalCallId)
      @kind = Kind::Local
      @provider = nil
    end

    def self.from_wire(value : String) : self
      if provider = ProviderCallId.new(value)
        new(provider)
      else
        new(LocalCallId.new)
      end
    end

    def local? : Bool
      @kind.local?
    end

    def wire : String
      @provider.try(&.as_str) || @local.to_s
    end

    def to_s(io : IO) : Nil
      io << wire
    end

    def <=>(other : self) : Int32
      comparison = @kind.value <=> other.kind.value
      comparison == 0 ? wire <=> other.wire : comparison
    end

    def hash(hasher)
      @kind.hash(hasher)
      wire.hash(hasher)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object { json.field(local? ? "local" : "provider", wire) }
    end

    def self.new(pull : JSON::PullParser) : self
      id = nil.as(CallId?)
      pull.read_object do |kind|
        raise MessageError.new("a call id stores one tagged identity") if id
        id = case kind
             when "provider" then new(ProviderCallId.new(pull))
             when "local"    then new(LocalCallId.new(pull))
             else                 raise MessageError.new("unknown call identity tag: #{kind}")
             end
      end
      id || raise MessageError.new("a call id requires a provider or local identity")
    end

    def self.from_json(json : String) : self
      new(JSON::PullParser.new(json))
    end
  end
end
