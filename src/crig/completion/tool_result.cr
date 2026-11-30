require "./stored_object"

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
        object = StoredObject.new(pull, "Tool result must be a JSON object")
        call = object.required("call", String, "Tool result requires call")
        name = object.required("name", String, "Tool result requires name")
        content = object.required("content", Array(ToolResultContent), "Tool result requires content")
        provider = object.optional("provider", ProviderCallId)
        error = object.has_key?("is_error") ? object.required("is_error", Bool, "Tool result is_error must be a boolean") : false
        new(call, name, content, provider, error, object.optional("local", Bool))
      end
    end
  end
end
