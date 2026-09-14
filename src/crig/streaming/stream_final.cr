module Crig
  # Policy selected by a provider adapter when a streamed tool input ends
  # without parseable JSON.
  enum UnparseableToolInput
    Drop
    EmptyObject
    Error
    Keep
  end

  # Authoritative fields supplied by a tool-input end event.
  struct ToolInputEnd
    getter id : StreamPartId
    getter tool_id : WireId?
    getter name : String?
    getter arguments : JSON::Any?
    getter call_id : String?
    getter signature : String?
    getter additional_params : JSON::Any?
    getter on_unparseable : UnparseableToolInput

    def initialize(
      @id : StreamPartId,
      @on_unparseable : UnparseableToolInput,
      @tool_id : WireId? = nil,
      @name : String? = nil,
      @arguments : JSON::Any? = nil,
      @call_id : String? = nil,
      @signature : String? = nil,
      @additional_params : JSON::Any? = nil,
    )
    end
  end

  # The normalized terminal record of a stream. `raw` remains the parsed
  # provider-native terminal payload for type-erased callers.
  struct StreamFinal
    getter provider : String
    getter raw : JSON::Any
    getter usage : Completion::Usage
    getter finish_reason : Completion::FinishReason?
    getter message_id : String?
    getter response_id : String?
    getter provider_request_id : String?
    getter model : String?

    def initialize(
      @provider : String,
      @raw : JSON::Any,
      @usage : Completion::Usage = Completion::Usage.new,
      message_id : String? = nil,
      response_id : String? = nil,
      provider_request_id : String? = nil,
      @model : String? = nil,
      @finish_reason : Completion::FinishReason? = nil,
    )
      @message_id = message_id.presence
      @response_id = response_id.presence
      @provider_request_id = provider_request_id.presence
    end

    def identity : Completion::ResponseIdentity
      Completion::ResponseIdentity.new(@message_id, @response_id, @provider_request_id)
    end
  end
end
