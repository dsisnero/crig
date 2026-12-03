require "base64"

module Crig::Providers::Gemini
  enum CodeExecutionOutcome
    Unspecified
    Ok
    Failed
    DeadlineExceeded

    def self.parse(value : String) : self
      case value
      when "OUTCOME_UNSPECIFIED"       then Unspecified
      when "OUTCOME_OK"                then Ok
      when "OUTCOME_FAILED"            then Failed
      when "OUTCOME_DEADLINE_EXCEEDED" then DeadlineExceeded
      else
        raise Crig::ProviderError.response("Unknown Gemini code execution outcome: #{value}")
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(
        case self
        in .unspecified?       then "OUTCOME_UNSPECIFIED"
        in .ok?                then "OUTCOME_OK"
        in .failed?            then "OUTCOME_FAILED"
        in .deadline_exceeded? then "OUTCOME_DEADLINE_EXCEEDED"
        end
      )
    end

    def self.new(pull : JSON::PullParser)
      parse(pull.read_string)
    end
  end
end
