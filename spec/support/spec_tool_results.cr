module Crig
  # A tool result answering `call`, as the runtime builds one from the call it
  # answers: the same identity, the executed tool's name and its output.
  def self.spec_tool_result(call : Completion::CallId, output : String, name : String = "tool") : Completion::UserContent
    content = [Completion::ToolResultContent.text(output)] of Completion::ToolResultContent
    Completion::UserContent.tool_result(call, name, content)
  end

  def self.spec_tool_result(call_id : String, output : String, name : String = "tool") : Completion::UserContent
    spec_tool_result(Completion::CallId.from_wire(call_id), output, name)
  end
end

module Crig
  # A tool result whose content is one structured JSON value.
  def self.spec_tool_result_json(call_id : String, value : JSON::Any, name : String = "tool") : Completion::UserContent
    content = [Completion::ToolResultContent.json(value)] of Completion::ToolResultContent
    Completion::UserContent.tool_result(Completion::CallId.from_wire(call_id), name, content)
  end
end
