require "base64"

module Crig::Providers::Gemini
  struct SafetySetting
    include JSON::Serializable

    getter category : HarmCategory
    getter threshold : HarmBlockThreshold

    def initialize(@category : HarmCategory, @threshold : HarmBlockThreshold)
    end
  end
end
