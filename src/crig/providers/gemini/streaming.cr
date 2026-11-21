module Crig
  module Providers
    module Gemini
      # The native record a GenerateContent reply ends with (upstream
      # `providers/gemini/streaming.rs::StreamingCompletionResponse`, #2538):
      # the usage the reply last reported, the finish reason and message it
      # ended on, and the model version and response id it stated.
      #
      # It is what the decoder writes as the reply's provider document, so a
      # streamed reply carries the record its chunks built rather than its last
      # chunk alone. `usage_metadata` is the raw wire shape: the normalized
      # counters are `#token_usage`'s.
      struct StreamingCompletionResponse
        include JSON::Serializable

        @[JSON::Field(key: "usageMetadata")]
        getter usage_metadata : UsageMetadata
        @[JSON::Field(key: "finishReason")]
        getter finish_reason : Crig::Providers::Gemini::FinishReason?
        @[JSON::Field(key: "finishMessage")]
        getter finish_message : String?
        @[JSON::Field(key: "modelVersion")]
        getter model_version : String?
        @[JSON::Field(key: "responseId")]
        getter response_id : String?

        def initialize(
          @usage_metadata : UsageMetadata = UsageMetadata.new(0),
          @finish_reason : Crig::Providers::Gemini::FinishReason? = nil,
          @finish_message : String? = nil,
          @model_version : String? = nil,
          @response_id : String? = nil,
        )
        end

        def token_usage : Crig::Completion::Usage
          usage_metadata.token_usage
        end

        # The record's document, with the fields the provider did not state
        # omitted rather than written as null (upstream's derive, whose every
        # optional field is `skip_serializing_if = "Option::is_none"`).
        def to_json_any : JSON::Any
          JSON.parse(
            JSON.build do |json|
              json.object do
                json.field "usageMetadata" do
                  @usage_metadata.to_json(json)
                end
                if reason = @finish_reason
                  json.field "finishReason" do
                    reason.to_json(json)
                  end
                end
                if message = @finish_message
                  json.field "finishMessage", message
                end
                if model_version = @model_version
                  json.field "modelVersion", model_version
                end
                if response_id = @response_id
                  json.field "responseId", response_id
                end
              end
            end,
          )
        end
      end
    end
  end
end
