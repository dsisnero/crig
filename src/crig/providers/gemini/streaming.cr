module Crig
  module Providers
    module Gemini
      # The parts every Gemini wire writes the same way (upstream
      # `providers/gemini/streaming.rs::shared_parts`, #2538).
      module SharedParts
        # Write a whole function call. An id-less call gets an id rig issues,
        # never a fabricated provider id, even when it shares a tool name; a
        # nameless one is dropped.
        #
        # A single-identifier wire states the id it was given as the provider's
        # `call_id` and leaves `item_id` empty: filling both would fabricate a
        # dual identity. The `wire_id` is the provider's own (`fc_…`), never the
        # id rig issued.
        def self.function_call(
          writer : W,
          name : String,
          args : JSON::Any,
          wire_id : String?,
          signature : String?,
        ) : Nil forall W
          return if name.empty?

          writer.tool_call(
            Crig::Completion::ToolCall.new(
              wire_id || "",
              Crig::Completion::ToolFunction.new(name, args),
              signature: signature,
              provider: wire_id.try { |id| Crig::Completion::ProviderCallId.new(id) },
            ),
          )
        end
      end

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
