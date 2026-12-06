require "../../operation/priced"

module Crig
  module Providers
    module OpenAI
      OPENAI_RESPONSES_EXTRAS_KEY = "openai_responses"

      # The identity a replayed assistant tool call sends (upstream's
      # `OutputFunctionCall` `call_id`/`id` pair, read off the raw item): the
      # provider's own call id and `fc_…` item id when it issued the call,
      # otherwise rig's wire id and no item id. A call rig issued has no provider
      # id to name, and the API pairs a call with its output by `call_id` alone,
      # so replaying one must not require an identity it never had.
      def self.function_call_identity(tool_call : Crig::Completion::ToolCall, item : JSON::Any? = nil) : Tuple(String, String)
        # `id` is a native `fc_…` item id and nothing else: the API rejects an
        # id minted elsewhere, so any other id travels paired by `call_id` alone.
        raw = item.try(&.as_h?).try(&.["id"]?).try(&.as_s?)
        item_id = raw && raw.starts_with?("fc_") ? raw : ""
        {tool_call.id.wire, item_id}
      end

      def self.build_json_any(& : JSON::Builder ->) : JSON::Any
        JSON.parse(JSON.build do |json|
          yield json
        end)
      end

      def self.output_text_extras(additional_params : JSON::Any?) : JSON::Any?
        return unless additional_params

        additional_fields = additional_params.as_h?
        return unless additional_fields

        extras = additional_fields[OPENAI_RESPONSES_EXTRAS_KEY]?
        return unless extras

        fields = extras.as_h?
        return unless fields

        retained = fields.reject { |key, _| key == "type" || key == "text" }
        return if retained.empty?

        JSON.parse(retained.to_json)
      end

      enum Include
        FileSearchCallResults
        WebSearchCallResults
        WebSearchCallActionSources
        MessageInputImageImageUrl
        ComputerCallOutputOutputImageUrl
        ReasoningEncryptedContent
        CodeInterpreterCallOutputs
        MessageOutputTextLogprobs

        def to_wire : String
          case self
          in .file_search_call_results?
            "file_search_call.results"
          in .web_search_call_results?
            "web_search_call.results"
          in .web_search_call_action_sources?
            "web_search_call.action.sources"
          in .message_input_image_image_url?
            "message.input_image.image_url"
          in .computer_call_output_output_image_url?
            "computer_call_output.output.image_url"
          in .reasoning_encrypted_content?
            "reasoning.encrypted_content"
          in .code_interpreter_call_outputs?
            "code_interpreter_call.outputs"
          in .message_output_text_logprobs?
            "message.output_text.logprobs"
          end
        end
      end

      enum TruncationStrategy
        Auto
        Disabled

        def to_wire : String
          disabled? ? "disabled" : "auto"
        end

        def self.from_wire(value : String) : self
          case value.downcase
          when "auto"
            Auto
          when "disabled"
            Disabled
          else
            raise ArgumentError.new("Unknown truncation strategy: #{value}")
          end
        end
      end

      struct OpenAIServiceTier
        enum Kind
          Auto
          Default
          Flex
          Standard
          Priority
          Other
        end

        getter kind : Kind
        getter raw : String?

        Auto     = new(Kind::Auto)
        Default  = new(Kind::Default)
        Flex     = new(Kind::Flex)
        Standard = new(Kind::Standard)
        Priority = new(Kind::Priority)

        def initialize(@kind : Kind, @raw : String? = nil)
        end

        def to_wire : String
          case @kind
          in .auto?     then "auto"
          in .default?  then "default"
          in .flex?     then "flex"
          in .standard? then "standard"
          in .priority? then "priority"
          in .other?    then @raw || "other"
          end
        end

        def self.from_wire(value : String) : self
          case value.downcase
          when "auto"     then Auto
          when "default"  then Default
          when "flex"     then Flex
          when "standard" then Standard
          when "priority" then Priority
          else                 new(Kind::Other, value)
          end
        end
      end

      enum ReasoningMode
        Standard
        Pro

        def to_wire : String
          case self
          in .standard? then "standard"
          in .pro?      then "pro"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "standard" then Standard
          when "pro"      then Pro
          else                 raise ArgumentError.new("Unknown reasoning mode: #{value}")
          end
        end
      end

      enum ReasoningContext
        Auto
        AllTurns
        CurrentTurn

        def to_wire : String
          case self
          in .auto?         then "auto"
          in .all_turns?    then "all_turns"
          in .current_turn? then "current_turn"
          end
        end

        def self.from_wire(value : String) : self
          case value
          when "auto"         then Auto
          when "all_turns"    then AllTurns
          when "current_turn" then CurrentTurn
          else                     raise ArgumentError.new("Unknown reasoning context: #{value}")
          end
        end
      end

      enum ReasoningSummaryLevel
        Auto
        Concise
        Detailed

        def to_wire : String
          to_s.downcase
        end

        def self.from_wire(value : String) : self
          case value.downcase
          when "auto"
            Auto
          when "concise"
            Concise
          when "detailed"
            Detailed
          else
            raise ArgumentError.new("Unknown reasoning summary level: #{value}")
          end
        end
      end

      struct StructuredOutputsInput
        getter name : String
        getter schema : JSON::Any
        getter? strict : Bool

        def initialize(@name : String, @schema : JSON::Any, @strict : Bool = true)
        end

        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "name", @name
              json.field "schema" do
                @schema.to_json(json)
              end
              json.field "strict", @strict
            end
          end
        end
      end

      struct TextFormat
        enum Kind
          Text
          JsonSchema
        end

        getter kind : Kind
        getter json_schema : StructuredOutputsInput?

        def initialize(@kind : Kind = Kind::Text, @json_schema : StructuredOutputsInput? = nil)
        end

        def self.text : self
          new
        end

        def self.structured_output(name : String, schema : JSON::Any) : self
          new(Kind::JsonSchema, StructuredOutputsInput.new(name, schema))
        end

        def to_json_value : JSON::Any
          case @kind
          in .text?
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "text"
              end
            end
          in .json_schema?
            schema = @json_schema || raise Crig::EncodeError.request("Missing OpenAI structured output schema")
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "json_schema"
                json.field "name", schema.name
                json.field "schema" do
                  schema.schema.to_json(json)
                end
                json.field "strict", schema.strict?
              end
            end
          end
        end
      end

      struct TextConfig
        getter format : TextFormat

        def initialize(@format : TextFormat = TextFormat.text)
        end

        def self.structured_output(name : String, schema : JSON::Any) : self
          new(TextFormat.structured_output(name, schema))
        end

        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "format" do
                @format.to_json_value.to_json(json)
              end
            end
          end
        end
      end

      struct ResponsesToolDefinition
        include JSON::Serializable

        getter name : String = ""
        getter parameters : JSON::Any = JSON.parse("null")
        @[JSON::Field(key: "strict")]
        getter strict_raw : JSON::Any?
        @[JSON::Field(key: "type")]
        getter kind : String = "function"
        getter description : String = ""
        include JSON::Serializable::Unmapped

        def strict? : Bool
          raw = @strict_raw
          return false unless raw
          raw.as_bool
        rescue
          false
        end

        def initialize(
          @name : String,
          @parameters : JSON::Any,
          @description : String,
          strict : Bool = false,
          @kind : String = "function",
          @strict_raw : JSON::Any? = nil,
        )
          @strict_raw ||= JSON::Any.new(strict)
        end

        def self.from_tool_definition(tool : Crig::Completion::ToolDefinition) : self
          new(
            name: tool.name.to_s,
            parameters: tool.parameters,
            description: tool.description,
          )
        end

        def self.function(name : String, description : String, parameters : JSON::Any) : self
          new(
            name: name,
            parameters: parameters,
            description: description,
            strict: false,
            kind: "function",
          )
        end

        # Creates a strict function tool: the schema is sanitized to OpenAI's
        # strict subset and `strict: true` is explicitly serialized.
        def self.strict_function(name : String, description : String, parameters : JSON::Any) : self
          function(name, description, parameters).with_strict
        end

        # Enables strict mode for this function tool, sanitizing its schema to
        # OpenAI's strict subset. Hosted tools are returned unchanged because
        # strict mode only applies to function tools.
        def with_strict : self
          if @kind == "function"
            self.class.new(
              name: @name,
              parameters: OpenAI.sanitize_schema(@parameters),
              description: @description,
              strict: true,
              kind: @kind,
            )
          else
            self
          end
        end

        def self.hosted(kind : String) : self
          new(
            name: "",
            parameters: JSON.parse("null"),
            description: "",
            strict: false,
            kind: kind,
          )
        end

        def self.web_search : self
          hosted("web_search")
        end

        def self.file_search : self
          hosted("file_search")
        end

        def self.computer_use : self
          hosted("computer_use")
        end

        def with_config(key : String, value : JSON::Any) : self
          mapped = json_unmapped.dup
          mapped[key] = value
          copy = self.class.from_json(to_json_value.to_json)
          mapped.each { |config_key, config_value| copy.json_unmapped[config_key] = config_value }
          copy
        end

        # Mirrors rig-core's manual serializer: `strict` is always present on
        # function tools (the Responses API treats an omitted `strict` as
        # "attempt strict mode", so `false` must reach the wire explicitly)
        # and is never present on hosted tools, which answer the field with a
        # 400. Empty names, null parameters and empty descriptions are omitted.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "type", @kind
            json.field "name", @name unless @name.empty?
            unless @parameters.raw.nil?
              json.field "parameters" do
                @parameters.to_json(json)
              end
            end
            json.field "strict", strict? if @kind == "function"
            json.field "description", @description unless @description.empty?
            json_unmapped.each do |key, value|
              json.field key do
                value.to_json(json)
              end
            end
          end
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end
      end

      enum SystemInstructionsPlacement
        Instructions
        AllInstructions
        InputSystemMessages
      end

      struct ResponsesCompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String
        getter system_instructions_placement : SystemInstructionsPlacement
        getter? strict_tools : Bool

        def initialize(@client : Client, @model : String, @system_instructions_placement : SystemInstructionsPlacement = SystemInstructionsPlacement::Instructions, @strict_tools : Bool = false)
        end

        def self.with_model(client : Client, model : String) : self
          new(client, model)
        end

        def with_model(model : String) : self
          self.class.new(@client, model, @system_instructions_placement, @strict_tools)
        end

        def with_system_instructions_placement(placement : SystemInstructionsPlacement) : self
          self.class.new(@client, @model, placement, @strict_tools)
        end

        def with_system_instructions_as_messages : self
          with_system_instructions_placement(SystemInstructionsPlacement::InputSystemMessages)
        end

        # Sanitize every request's function schemas and send `strict: true`.
        # Mirrors the Responses wire's `with_strict_tools` opt-in.
        def with_strict_tools : self
          self.class.new(@client, @model, @system_instructions_placement, true)
        end

        def completions_api : Crig::Providers::OpenAI::CompletionModel
          @client.completions_api.completion_model(@model)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # A unary call drives the Responses wire (upstream #2538): the wire
        # builds the body, addresses the endpoint and decodes the reply, and the
        # driver folds it. `system_instructions_placement` and `strict_tools`
        # are the wire's own options.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("openai", @model, request.system_instructions, nil)
          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          span.end_span
          response
        end

        # Stream native indexed items and finish with the original folded response.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          wire_model.stream(request)
        end

        # The wire this model drives, with the model's own options applied. The
        # websocket session drives the same wire, so a socket turn and an HTTP
        # turn share one encoder and one decoder.
        def responses_wire : Crig::Providers::OpenAI::Responses
          wire = @client.config.responses(@model)
          wire = wire.with_system_instructions_placement(@system_instructions_placement)
          wire = wire.with_strict_tools if @strict_tools
          wire
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Responses,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            responses_wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        # The Responses body this model sends, before serialization: the wire's
        # own encoder, so a host that inspects the body sees exactly what travels.
        def create_completion_request(request : Crig::Completion::Request::CompletionRequest) : JSON::Any
          responses_wire.responses_request(request, streaming: false)
        end

        # A request the model cannot build is reported as the request failure it
        # is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        # The Responses wire converts at its own dispatch boundary; a host that
        # asks this model for the body converts here.
        def build_request(request : Crig::Completion::Request::CompletionRequest) : JSON::Any
          create_completion_request(request)
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        private def merge_json_hashes(
          left : Hash(String, JSON::Any),
          right : Hash(String, JSON::Any),
        ) : Hash(String, JSON::Any)
          merged = left.dup
          right.each do |key, value|
            merged[key] = if existing = merged[key]?
                            merge_json_values(existing, value)
                          else
                            value
                          end
          end
          merged
        end

        private def merge_json_values(left : JSON::Any, right : JSON::Any) : JSON::Any
          left_hash = left.as_h?
          right_hash = right.as_h?
          return right unless left_hash && right_hash
          JSON.parse(merge_json_hashes(left_hash, right_hash).to_json)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::OpenAI::ResponsesCompletionModel)

        def with_system_instructions_placement(placement : SystemInstructionsPlacement) : Client
          Client.new(@api_key, @base_url, placement)
        end

        def with_system_instructions_as_messages : Client
          with_system_instructions_placement(SystemInstructionsPlacement::InputSystemMessages)
        end

        def completion_model(model : String) : Crig::Providers::OpenAI::ResponsesCompletionModel
          Crig::Providers::OpenAI::ResponsesCompletionModel.new(self, model, @system_instructions_placement)
        end

        def post_json(path : String, body : String, headers : Hash(String, String) = {} of String => String) : HTTP::Client::Response
          all_headers = HTTP::Headers{
            "Authorization" => "Bearer #{@api_key.token}",
            "Content-Type"  => "application/json",
            "Accept"        => "application/json",
          }
          headers.each { |key, value| all_headers[key] = value }
          HTTP::Client.exec("POST", build_uri(path), headers: all_headers, body: body)
        end

        private def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end
    end
  end
end
