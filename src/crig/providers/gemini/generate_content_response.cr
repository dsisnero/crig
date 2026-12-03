require "base64"

module Crig::Providers::Gemini
  struct GenerateContentResponse
    include JSON::Serializable

    @[JSON::Field(key: "responseId")]
    getter response_id : String = ""
    getter candidates : Array(ContentCandidate) = [] of ContentCandidate
    @[JSON::Field(key: "promptFeedback")]
    getter prompt_feedback : PromptFeedback?
    @[JSON::Field(key: "usageMetadata")]
    getter usage_metadata : UsageMetadata?
    @[JSON::Field(key: "modelVersion")]
    getter model_version : String?
    # The service's in-band abort, when it sent one instead of a reply.
    getter error : JSON::Any?

    def initialize(
      @response_id : String = "",
      @candidates : Array(ContentCandidate) = [] of ContentCandidate,
      @prompt_feedback : PromptFeedback? = nil,
      @usage_metadata : UsageMetadata? = nil,
      @model_version : String? = nil,
      @error : JSON::Any? = nil,
    )
    end
  end
end
