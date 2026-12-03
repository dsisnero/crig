require "base64"

module Crig::Providers::Gemini
  struct ContentCandidate
    include JSON::Serializable

    getter content : Content?
    @[JSON::Field(key: "finishReason")]
    getter finish_reason : FinishReason?
    @[JSON::Field(key: "safetyRatings")]
    getter safety_ratings : Array(SafetyRating)?
    @[JSON::Field(key: "citationMetadata")]
    getter citation_metadata : CitationMetadata?
    @[JSON::Field(key: "tokenCount")]
    getter token_count : Int32?
    @[JSON::Field(key: "avgLogprobs")]
    getter avg_logprobs : Float64?
    @[JSON::Field(key: "logprobsResult")]
    getter logprobs_result : LogprobsResult?
    getter index : Int32?
    @[JSON::Field(key: "finishMessage")]
    getter finish_message : String?

    def initialize(
      @content : Content? = nil,
      @finish_reason : FinishReason? = nil,
      @safety_ratings : Array(SafetyRating)? = nil,
      @citation_metadata : CitationMetadata? = nil,
      @token_count : Int32? = nil,
      @avg_logprobs : Float64? = nil,
      @logprobs_result : LogprobsResult? = nil,
      @index : Int32? = nil,
      @finish_message : String? = nil,
    )
    end
  end
end
