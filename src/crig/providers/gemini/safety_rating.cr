require "base64"

module Crig::Providers::Gemini
  struct SafetyRating
    include JSON::Serializable

    getter category : HarmCategory
    getter probability : HarmProbability

    def initialize(@category : HarmCategory, @probability : HarmProbability)
    end
  end
end
