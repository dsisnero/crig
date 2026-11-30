module Crig::Providers::OpenAI
  # The Responses selector shape, shared by native and remaining typed callers.
  module ResponsesToolChoice
    def self.encode(tool_choice : Crig::Completion::ToolChoice?) : JSON::Any?
      return unless tool_choice

      case tool_choice.kind
      in .auto?
        JSON::Any.new("auto")
      in .none?
        JSON::Any.new("none")
      in .required?
        JSON::Any.new("required")
      in .specific?
        names = tool_choice.function_names
        raise Crig::EncodeError.request("OpenAI Responses specific tool choice requires at least one function name") if names.empty?

        if names.size == 1
          JSON.parse(%({"type":"function","name":#{names.first.to_json}}))
        else
          JSON.parse({
            "type"  => "allowed_tools",
            "mode"  => "required",
            "tools" => names.map { |name| {"type" => "function", "name" => name} },
          }.to_json)
        end
      end
    end
  end
end
