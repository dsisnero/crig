require "base64"

module Crig::Providers::Gemini
  struct FinishReason
    enum Kind
      FinishReasonUnspecified
      Stop
      MaxTokens
      Safety
      Recitation
      Language
      Other
      Blocklist
      ProhibitedContent
      Spii
      MalformedFunctionCall
      UnexpectedToolCall
      MissingThoughtSignature
      TooManyToolCalls
      MalformedResponse
      Unknown
    end

    getter kind : Kind
    getter raw : String?

    FinishReasonUnspecified = new(Kind::FinishReasonUnspecified)
    Stop                    = new(Kind::Stop)
    MaxTokens               = new(Kind::MaxTokens)
    Safety                  = new(Kind::Safety)
    Recitation              = new(Kind::Recitation)
    Language                = new(Kind::Language)
    Other                   = new(Kind::Other)
    Blocklist               = new(Kind::Blocklist)
    ProhibitedContent       = new(Kind::ProhibitedContent)
    Spii                    = new(Kind::Spii)
    MalformedFunctionCall   = new(Kind::MalformedFunctionCall)
    UnexpectedToolCall      = new(Kind::UnexpectedToolCall)
    MissingThoughtSignature = new(Kind::MissingThoughtSignature)
    TooManyToolCalls        = new(Kind::TooManyToolCalls)
    MalformedResponse       = new(Kind::MalformedResponse)

    def initialize(@kind : Kind, @raw : String? = nil)
    end

    # ameba:disable Metrics/CyclomaticComplexity
    def self.parse(value : String) : self
      case value
      when "FINISH_REASON_UNSPECIFIED" then FinishReasonUnspecified
      when "STOP"                      then Stop
      when "MAX_TOKENS"                then MaxTokens
      when "SAFETY"                    then Safety
      when "RECITATION"                then Recitation
      when "LANGUAGE"                  then Language
      when "OTHER"                     then Other
      when "BLOCKLIST"                 then Blocklist
      when "PROHIBITED_CONTENT"        then ProhibitedContent
      when "SPII"                      then Spii
      when "MALFORMED_FUNCTION_CALL"   then MalformedFunctionCall
      when "UNEXPECTED_TOOL_CALL"      then UnexpectedToolCall
      when "MISSING_THOUGHT_SIGNATURE" then MissingThoughtSignature
      when "TOO_MANY_TOOL_CALLS"       then TooManyToolCalls
      when "MALFORMED_RESPONSE"        then MalformedResponse
      else                                  new(Kind::Unknown, value)
      end
    end

    # ameba:enable Metrics/CyclomaticComplexity

    def self.new(pull : JSON::PullParser) : self
      parse(pull.read_string)
    end

    def finish_reason_unspecified? : Bool
      @kind.finish_reason_unspecified?
    end

    def stop? : Bool
      @kind.stop?
    end

    def max_tokens? : Bool
      @kind.max_tokens?
    end

    def safety? : Bool
      @kind.safety?
    end

    def recitation? : Bool
      @kind.recitation?
    end

    def language? : Bool
      @kind.language?
    end

    def other? : Bool
      @kind.other?
    end

    def blocklist? : Bool
      @kind.blocklist?
    end

    def prohibited_content? : Bool
      @kind.prohibited_content?
    end

    def spii? : Bool
      @kind.spii?
    end

    def malformed_function_call? : Bool
      @kind.malformed_function_call?
    end

    def unexpected_tool_call? : Bool
      @kind.unexpected_tool_call?
    end

    def missing_thought_signature? : Bool
      @kind.missing_thought_signature?
    end

    def too_many_tool_calls? : Bool
      @kind.too_many_tool_calls?
    end

    def malformed_response? : Bool
      @kind.malformed_response?
    end

    def unknown? : Bool
      @kind.unknown?
    end

    def to_wire : String
      case @kind
      in .finish_reason_unspecified? then "FINISH_REASON_UNSPECIFIED"
      in .stop?                      then "STOP"
      in .max_tokens?                then "MAX_TOKENS"
      in .safety?                    then "SAFETY"
      in .recitation?                then "RECITATION"
      in .language?                  then "LANGUAGE"
      in .other?                     then "OTHER"
      in .blocklist?                 then "BLOCKLIST"
      in .prohibited_content?        then "PROHIBITED_CONTENT"
      in .spii?                      then "SPII"
      in .malformed_function_call?   then "MALFORMED_FUNCTION_CALL"
      in .unexpected_tool_call?      then "UNEXPECTED_TOOL_CALL"
      in .missing_thought_signature? then "MISSING_THOUGHT_SIGNATURE"
      in .too_many_tool_calls?       then "TOO_MANY_TOOL_CALLS"
      in .malformed_response?        then "MALFORMED_RESPONSE"
      in .unknown?                   then @raw || "UNKNOWN"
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
