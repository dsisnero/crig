module Crig
  module Completion
    struct ToolResult
      getter? error : Bool
      getter? local : Bool
      getter call : String
      getter provider : ProviderCallId?
      getter name : String
      getter content : Array(ToolResultContent)

      def initialize(call : String, name : String, @content : Array(ToolResultContent), @provider : ProviderCallId? = nil, @error : Bool = false, local : Bool? = nil)
        @local = local.nil? ? call.empty? : local
        @call = call.empty? ? Crig.generate_id : call
        # A result names the call it answers, so its name is a tool name and is
        # never empty (upstream `ToolResult.name` is a `ToolName`).
        @name = ToolName.new(name).to_s
      end

      # Compatibility constructor for the pre-v0.42 public shape. New code
      # must use the explicit call, name, ordered-content form above.
      def initialize(id : String, content : Crig::OneOrMany(ToolResultContent), call_id : String? = nil)
        initialize(id, id, content.to_a, call_id ? ProviderCallId.new(call_id) : nil)
      end

      def id : String
        @call
      end

      def call_id : String?
        @provider.try(&.call_id)
      end

      def wire_call_id : String
        @provider.try(&.call_id) || @call
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      # The result's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        json.field "call", @call
        json.field "is_error", true if @error
        json.field "local", true if @local
        if provider = @provider
          json.field "provider", provider
        end
        json.field "name", @name
        json.field "content" do
          json.array { @content.each(&.to_json(json)) }
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Tool result must be a JSON object")
        call = object["call"]?.try(&.as_s?) || raise MessageError.new("Tool result requires call")
        name = object["name"]?.try(&.as_s?) || raise MessageError.new("Tool result requires name")
        content = object["content"]?.try(&.as_a?).try { |items| items.map { |item| ToolResultContent.from_json(item.to_json) } } || raise MessageError.new("Tool result requires content")
        provider = object["provider"]?.try { |provider_value| ProviderCallId.from_json(provider_value.to_json) }
        error = object["is_error"]?.try(&.as_bool?)
        if object.has_key?("is_error") && error.nil?
          raise MessageError.new("Tool result is_error must be a boolean")
        end
        new(call, name, content, provider, error || false, object["local"]?.try(&.as_bool?))
      end
    end
  end
end
