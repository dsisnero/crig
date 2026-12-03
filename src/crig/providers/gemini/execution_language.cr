require "base64"

module Crig::Providers::Gemini
  enum ExecutionLanguage
    LanguageUnspecified
    Python

    def self.parse(value : String) : self
      case value
      when "LANGUAGE_UNSPECIFIED" then LanguageUnspecified
      when "PYTHON"               then Python
      else
        raise Crig::ProviderError.response("Unknown Gemini execution language: #{value}")
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(
        case self
        in .language_unspecified? then "LANGUAGE_UNSPECIFIED"
        in .python?               then "PYTHON"
        end
      )
    end

    def self.new(pull : JSON::PullParser)
      parse(pull.read_string)
    end
  end
end
