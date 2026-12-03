require "base64"

module Crig::Providers::Gemini
  struct BlockReason
    enum Kind
      BlockReasonUnspecified
      Safety
      Other
      Blocklist
      ProhibitedContent
      Unknown
    end

    getter kind : Kind
    getter raw : String?

    BlockReasonUnspecified = new(Kind::BlockReasonUnspecified)
    Safety                 = new(Kind::Safety)
    Other                  = new(Kind::Other)
    Blocklist              = new(Kind::Blocklist)
    ProhibitedContent      = new(Kind::ProhibitedContent)

    def initialize(@kind : Kind, @raw : String? = nil)
    end

    def self.parse(value : String) : self
      case value
      when "BLOCK_REASON_UNSPECIFIED" then BlockReasonUnspecified
      when "SAFETY"                   then Safety
      when "OTHER"                    then Other
      when "BLOCKLIST"                then Blocklist
      when "PROHIBITED_CONTENT"       then ProhibitedContent
      else                                 new(Kind::Unknown, value)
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
      in .block_reason_unspecified? then "BLOCK_REASON_UNSPECIFIED"
      in .safety?                   then "SAFETY"
      in .other?                    then "OTHER"
      in .blocklist?                then "BLOCKLIST"
      in .prohibited_content?       then "PROHIBITED_CONTENT"
      in .unknown?                  then @raw || "UNKNOWN"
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
