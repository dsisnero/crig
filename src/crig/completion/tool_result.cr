require "./stored_object"
require "./call_id"

module Crig::Completion
  struct ToolResult
    getter call : CallId
    getter name : ToolName
    getter content : Array(ToolResultContent)
    getter? error : Bool

    def initialize(@call : CallId, name : ToolName | String, @content : Array(ToolResultContent), @error : Bool = false)
      @name = ToolName.from(name)
    end

    def write_fields(json : JSON::Builder) : Nil
      json.field "call", @call
      json.field "name", @name
      json.field "content", @content
      json.field "is_error", true if @error
    end

    def to_json(json : JSON::Builder) : Nil
      json.object { write_fields(json) }
    end

    def self.new(pull : JSON::PullParser) : self
      object = StoredObject.new(pull, "Tool result must be a JSON object")
      call = object.required("call", CallId, "Tool result requires a tagged call identity")
      name = object.required("name", String, "Tool result requires name")
      content = object.required("content", Array(ToolResultContent), "Tool result requires content")
      error = object.has_key?("is_error") ? object.required("is_error", Bool, "Tool result is_error must be a boolean") : false
      new(call, name, content, error)
    end
  end
end
