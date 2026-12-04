require "./call_id"
require "./stored_object"

module Crig::Completion
  # A canonical call has one identity; provider-specific slots live in native.
  struct ToolCall
    property native : Native? = nil
    getter id : CallId
    property function : ToolFunction

    def initialize(@id : CallId, @function : ToolFunction)
    end

    def self.from_wire(wire_id : String, function : ToolFunction) : self
      new(CallId.from_wire(wire_id), function)
    end

    def with_id(id : CallId) : self
      call = self.class.new(id, @function)
      call.native = @native
      call
    end

    def result(content : Array(ToolResultContent)) : ToolResult
      ToolResult.new(@id, @function.name, content)
    end

    def error_result(content : Array(ToolResultContent)) : ToolResult
      ToolResult.new(@id, @function.name, content, error: true)
    end

    def write_fields(json : JSON::Builder) : Nil
      json.field "id", @id
      json.field "function", @function
      json.field "native", @native if @native
    end

    def to_json(json : JSON::Builder) : Nil
      json.object { write_fields(json) }
    end

    def self.new(pull : JSON::PullParser) : self
      object = StoredObject.new(pull, "Tool call must be a JSON object")
      call = new(object.required("id", CallId, "Tool call requires a tagged id"), object.required("function", ToolFunction, "Tool call requires function"))
      call.native = object.raw("native").try { |metadata| Native.lenient(metadata) }
      call
    end
  end
end
