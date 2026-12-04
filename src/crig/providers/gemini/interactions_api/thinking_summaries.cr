module Crig::Providers::Gemini::Interactions
  enum ThinkingSummaries
    Auto
    None

    def to_json(json : JSON::Builder) : Nil
      json.string(to_s.downcase)
    end

    def self.new(pull : JSON::PullParser)
      parse(pull.read_string)
    end
  end
end
