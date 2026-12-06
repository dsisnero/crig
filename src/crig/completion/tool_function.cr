module Crig::Completion
  # Arguments are always objects. Invalid input retains its exact source text
  # beside whatever object a cut-off prefix still states (message.rs).
  struct ToolFunction
    getter name : ToolName
    getter arguments : JSON::Any
    property invalid_arguments : String?

    def initialize(name : ToolName | String, arguments : JSON::Any)
      @name = ToolName.from(name)
      @invalid_arguments = nil
      @arguments = JSON.parse("{}")
      if arguments.as_h?
        @arguments = arguments
      elsif text = arguments.as_s?
        parsed = self.class.parse(name, text)
        @arguments = parsed.arguments
        @invalid_arguments = parsed.invalid_arguments
      elsif !arguments.raw.nil?
        @invalid_arguments = arguments.to_json
      end
    end

    def name=(name : ToolName | String) : ToolName
      @name = ToolName.from(name)
    end

    def self.parse(name : ToolName | String, text : String) : self
      parsed = Crig::JSONUtils.parse_tool_arguments(text)
      unwrapped = false
      if inner = parsed.as_s?
        unwrapped = true
        begin
          parsed = JSON.parse(inner)
        rescue JSON::ParseException
          parsed = JSON::Any.new(false)
        end
      end
      return new(name, parsed) if parsed.as_h? || (parsed.raw.nil? && !unwrapped)

      function = new(name, JSON.parse("{}"))

      function.invalid_arguments = text

      function
    rescue JSON::ParseException
      partial = Crig::JSONUtils.parse_partial_object(text) || JSON.parse("{}")
      function = new(name, partial)
      function.invalid_arguments = text
      function
    end

    def arguments_value : JSON::Any
      @arguments
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "name", @name
        json.field "arguments", @arguments
        if invalid = @invalid_arguments
          json.field "invalid_arguments", invalid
        end
      end
    end

    def self.new(pull : JSON::PullParser) : self
      from_value(JSON::Any.new(pull))
    end

    def self.from_json(string : String) : self
      from_value(JSON.parse(string))
    end

    private def self.from_value(value : JSON::Any) : self
      object = value.as_h? || raise MessageError.new("Tool function must be a JSON object")
      name = object["name"]?.try(&.as_s?) || raise MessageError.new("Tool function requires name")
      function = new(name, object["arguments"]? || JSON::Any.new(nil))
      if invalid = object["invalid_arguments"]?.try(&.as_s?)
        function.invalid_arguments = invalid
      end
      function
    end
  end
end
