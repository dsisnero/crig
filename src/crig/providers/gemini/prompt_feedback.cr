require "base64"

module Crig::Providers::Gemini
  struct PromptFeedback
    include JSON::Serializable

    @[JSON::Field(key: "blockReason")]
    getter block_reason : BlockReason?
    @[JSON::Field(key: "safetyRatings")]
    getter safety_ratings : Array(SafetyRating)?

    def initialize(@block_reason : BlockReason? = nil, @safety_ratings : Array(SafetyRating)? = nil)
    end

    # The ratings a block is explained by, formatted for the refusal's
    # message (upstream's `, safety_ratings=[CATEGORY=PROBABILITY, …]`), or
    # nothing when the feedback carries none.
    def ratings_summary : String
      ratings = @safety_ratings
      return "" if ratings.nil? || ratings.empty?

      entries = ratings.map { |rating| "#{rating.category.to_wire}=#{rating.probability.to_wire}" }
      ", safety_ratings=[#{entries.join(", ")}]"
    end
  end
end
