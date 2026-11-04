require "./operation/malformed_tool_input"

module Crig
  # Optional structured recovery diagnostic supplementing a report's kind and
  # message (upstream `error::ErrorDetail`, #2582). Only failures a consumer may
  # want to *route* on carry one; the common case has none.
  struct ErrorDetail
    include JSON::Serializable

    # The one detail this build models.
    MALFORMED_TOOL_INPUT = "malformed_tool_input"

    # The detail's classification (`malformed_tool_input`).
    @[JSON::Field(key: "detail")]
    getter kind : String
    # The tool the model named.
    getter name : String
    # The call's id, retained for recovery actions such as tool results and
    # rollback.
    getter id : String
    # The raw argument text, byte for byte as accumulated.
    getter raw : String
    # The JSON parser's description of what was wrong.
    getter error : String

    def initialize(
      @kind : String,
      @name : String,
      @id : String,
      @raw : String,
      @error : String,
    )
    end

    # A tool block the provider declared complete carried input that is not
    # valid JSON.
    def self.malformed_tool_input(input : Crig::Operation::MalformedToolInput) : self
      new(MALFORMED_TOOL_INPUT, input.tool_name, input.call_id, input.raw, input.detail)
    end

    def malformed_tool_input? : Bool
      @kind == MALFORMED_TOOL_INPUT
    end
  end
end
