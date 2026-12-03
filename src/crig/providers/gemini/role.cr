require "base64"

module Crig::Providers::Gemini
  enum Role
    User
    Model

    def self.parse(value : String) : self
      case value
      when "user"  then User
      when "model" then Model
      else
        raise Crig::ProviderError.response("Unknown Gemini role: #{value}")
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(to_s.downcase)
    end

    def self.new(pull : JSON::PullParser)
      parse(pull.read_string)
    end
  end
end
