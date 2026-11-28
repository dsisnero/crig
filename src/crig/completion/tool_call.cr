module Crig
  module Completion
    struct ToolCall
      @[JSON::Field(emit_null: false)]
      property native : Native? = nil

      property signature : String?
      property additional_params : JSON::Any?
      getter id : String
      property function : ToolFunction
      getter? local : Bool
      getter provider : ProviderCallId?

      def initialize(
        id : String,
        @function : ToolFunction,
        @signature : String? = nil,
        additional_params : JSON::Any? = nil,
        @provider : ProviderCallId? = nil,
        local : Bool? = nil,
      )
        @local = local.nil? ? id.empty? : local
        @id = id.empty? ? Crig.generate_id : id
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      # This call with its provider correlator (the wire's own id, which a
      # dual-identifier wire issues beside an output-item id).
      def with_call_id(call_id : String) : self
        provider = ProviderCallId.new(call_id, @provider.try(&.item_id))
        call = self.class.new(@id, @function, @signature, @additional_params, provider, local: @local)
        call.native = @native
        call
      end

      def with_signature(signature : String?) : self
        call = self.class.new(@id, @function, signature, @additional_params, @provider, local: @local)
        call.native = @native
        call
      end

      def with_additional_params(additional_params : JSON::Any?) : self
        call = self.class.new(@id, @function, @signature, additional_params, @provider, local: @local)
        call.native = @native
        call
      end

      # The result that answers this call (upstream `ToolCall::result`): it
      # answers under the call's own identity and name, so a pair can never
      # drift apart.
      def result(content : Array(Crig::Completion::ToolResultContent)) : Crig::Completion::ToolResult
        Crig::Completion::ToolResult.new(@id, @function.name, content, @provider, local: @local)
      end

      def error_result(content : Array(Crig::Completion::ToolResultContent)) : Crig::Completion::ToolResult
        Crig::Completion::ToolResult.new(@id, @function.name, content, @provider, error: true, local: @local)
      end

      def with_id(id : String) : self
        provider = @provider.try { |identity| ProviderCallId.new(id, identity.item_id) }
        call = self.class.new(id, @function, @signature, @additional_params, provider, local: @local)
        call.native = @native
        call
      end

      def wire_call_id : String
        @provider.try(&.call_id) || @id
      end

      def self.from_dual_wire(item_id : String, call_id : String, function : ToolFunction) : self
        provider = call_id.empty? ? nil : ProviderCallId.new(call_id, item_id.empty? ? nil : item_id)
        new(call_id, function, provider: provider)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      # The call's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        if native = @native
          json.field "native", native
        end
        json.field "id", @id
        json.field "local", true if @local
        if provider = @provider
          json.field "provider", provider
        end
        json.field "function", @function
        if signature = @signature
          json.field "signature", signature
        end
        if params = @additional_params
          json.field "additional_params", params
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Tool call must be a JSON object")
        # The pre-v0.43 shape named a second id beside `id`; identity is a
        # provider correlator now (upstream's tagged `CallId`), so a document
        # carrying it names nothing recoverable and does not load.
        if object["call_id"]?
          raise MessageError.new("A tool call states its provider id in provider, not call_id")
        end
        id = object["id"]?.try(&.as_s?) || raise MessageError.new("Tool call requires id")
        function_value = object["function"]? || raise MessageError.new("Tool call requires function")
        function = ToolFunction.from_json(function_value.to_json)
        provider = object["provider"]?.try { |provider_value| ProviderCallId.from_json(provider_value.to_json) }

        call = new(
          id,
          function,
          signature: object["signature"]?.try(&.as_s?),
          additional_params: object["additional_params"]?,
          provider: provider,
          local: object["local"]?.try(&.as_bool?),
        )
        call.native = object["native"]?.try { |metadata| Native.lenient(metadata) }
        call
      end
    end
  end
end
