require "base64"

module Crig::Providers::Gemini
  enum ResponseModality
    Text
    Image
    Audio

    def to_wire : String
      case self
      in .text?  then "TEXT"
      in .image? then "IMAGE"
      in .audio? then "AUDIO"
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(to_wire)
    end

    def self.parse(value : String) : self
      case value
      when "TEXT"  then Text
      when "IMAGE" then Image
      when "AUDIO" then Audio
      else              raise Crig::ProviderError.response("Unknown Gemini response modality: #{value}")
      end
    end

    def self.new(pull : JSON::PullParser)
      parse(pull.read_string)
    end
  end
end
