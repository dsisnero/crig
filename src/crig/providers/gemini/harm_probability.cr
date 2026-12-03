require "base64"

module Crig::Providers::Gemini
  struct HarmProbability
    enum Kind
      HarmProbabilityUnspecified
      Negligible
      Low
      Medium
      High
      Unknown
    end

    getter kind : Kind
    getter raw : String?

    HarmProbabilityUnspecified = new(Kind::HarmProbabilityUnspecified)
    Negligible                 = new(Kind::Negligible)
    Low                        = new(Kind::Low)
    Medium                     = new(Kind::Medium)
    High                       = new(Kind::High)

    def initialize(@kind : Kind, @raw : String? = nil)
    end

    def self.parse(value : String) : self
      case value
      when "HARM_PROBABILITY_UNSPECIFIED" then HarmProbabilityUnspecified
      when "NEGLIGIBLE"                   then Negligible
      when "LOW"                          then Low
      when "MEDIUM"                       then Medium
      when "HIGH"                         then High
      else                                     new(Kind::Unknown, value)
      end
    end

    def self.new(pull : JSON::PullParser) : self
      parse(pull.read_string)
    end

    def unknown? : Bool
      @kind.unknown?
    end

    def to_wire : String
      case @kind
      in .harm_probability_unspecified? then "HARM_PROBABILITY_UNSPECIFIED"
      in .negligible?                   then "NEGLIGIBLE"
      in .low?                          then "LOW"
      in .medium?                       then "MEDIUM"
      in .high?                         then "HIGH"
      in .unknown?                      then @raw || "UNKNOWN"
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(to_wire)
    end

    def to_s(io : IO) : Nil
      io << to_wire
    end
  end
end
