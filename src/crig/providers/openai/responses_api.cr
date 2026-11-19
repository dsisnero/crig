module Crig
  module Providers
    module OpenAI
      OPENAI_RESPONSES_EXTRAS_KEY = "openai_responses"

      # The identity a replayed assistant tool call sends (upstream
      # `OutputFunctionCall`'s `call_id`/`id` pair): the provider's own call id
      # and `fc_…` item id when it issued the call, otherwise rig's wire id and
      # no item id. A call rig issued has no provider id to name, and the API
      # pairs a call with its output by `call_id` alone, so replaying one must
      # not require an identity it never had.
      def self.function_call_identity(tool_call : Crig::Completion::ToolCall) : Tuple(String, String)
        provider = tool_call.provider
        call_id = provider.try(&.call_id) || tool_call.wire_call_id
        item_id = provider.try(&.item_id) || ""
        {call_id, item_id}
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
        MessageInputImageImageUrl
        ComputerCallOutputOutputImageUrl
        ReasoningEncryptedContent
        CodeInterpreterCallOutputs

        def to_wire : String
          case self
          in .file_search_call_results?
            "file_search_call.results"
          in .message_input_image_image_url?
            "message.input_image.image_url"
          in .computer_call_output_output_image_url?
            "computer_call.output.image_url"
          in .reasoning_encrypted_content?
            "reasoning.encrypted_content"
          in .code_interpreter_call_outputs?
            "code_interpreter_call.outputs"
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

      enum ReasoningEffort
        None
        Minimal
        Low
        Medium
        High
        Xhigh
        Max

        def to_wire : String
          to_s.downcase
        end

        def self.from_wire(value : String) : self
          case value.downcase
          when "none"
            None
          when "minimal"
            Minimal
          when "low"
            Low
          when "medium"
            Medium
          when "high"
            High
          when "xhigh"
            Xhigh
          when "max"
            Max
          else
            raise ArgumentError.new("Unknown reasoning effort: #{value}")
          end
        end
      end

      enum ReasoningMode
        Pro

        def to_wire : String
          "pro"
        end

        def self.from_wire(value : String) : self
          return Pro if value == "pro"

          raise ArgumentError.new("Unknown reasoning mode: #{value}")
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

      struct Reasoning
        getter effort : ReasoningEffort?
        getter summary : ReasoningSummaryLevel?
        getter mode : ReasoningMode?
        getter context : ReasoningContext?

        def initialize(
          @effort : ReasoningEffort? = nil,
          @summary : ReasoningSummaryLevel? = nil,
          @mode : ReasoningMode? = nil,
          @context : ReasoningContext? = nil,
        )
        end

        def with_effort(reasoning_effort : ReasoningEffort) : self
          self.class.new(reasoning_effort, @summary, @mode, @context)
        end

        def with_summary_level(reasoning_summary_level : ReasoningSummaryLevel) : self
          self.class.new(@effort, reasoning_summary_level, @mode, @context)
        end

        def with_mode(reasoning_mode : ReasoningMode) : self
          self.class.new(@effort, @summary, reasoning_mode, @context)
        end

        def with_context(reasoning_context : ReasoningContext) : self
          self.class.new(@effort, @summary, @mode, reasoning_context)
        end

        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if effort = @effort
                json.field "effort", effort.to_wire
              end
              if mode = @mode
                json.field "mode", mode.to_wire
              end
              if context = @context
                json.field "context", context.to_wire
              end
              if summary = @summary
                json.field "summary", summary.to_wire
              end
            end
          end
        end
      end

      struct AdditionalParameters
        getter background : Bool?
        getter text : TextConfig?
        getter include : Array(Include)?
        getter top_p : Float64?
        getter truncation : TruncationStrategy?
        getter user : String?
        getter prompt_cache_key : String?
        getter prompt_cache_retention : String?
        getter metadata : Hash(String, JSON::Any)
        getter parallel_tool_calls : Bool?
        getter previous_response_id : String?
        getter reasoning : Reasoning?
        getter service_tier : OpenAIServiceTier?
        getter store : Bool?

        def initialize(
          @background : Bool? = nil,
          @text : TextConfig? = nil,
          @include : Array(Include)? = nil,
          @top_p : Float64? = nil,
          @truncation : TruncationStrategy? = nil,
          @user : String? = nil,
          @prompt_cache_key : String? = nil,
          @prompt_cache_retention : String? = nil,
          @metadata : Hash(String, JSON::Any) = {} of String => JSON::Any,
          @parallel_tool_calls : Bool? = nil,
          @previous_response_id : String? = nil,
          @reasoning : Reasoning? = nil,
          @service_tier : OpenAIServiceTier? = nil,
          @store : Bool? = nil,
        )
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h? || {} of String => JSON::Any
          include_values = hash["include"]?.try(&.as_a?).try do |entries|
            entries.compact_map { |entry| include_from_wire?(entry.as_s) }
          end

          reasoning = hash["reasoning"]?.try(&.as_h?).try do |reasoning_hash|
            reasoning_value = Reasoning.new
            if effort = reasoning_hash["effort"]?.try(&.as_s?)
              reasoning_value = reasoning_value.with_effort(ReasoningEffort.from_wire(effort))
            end
            if summary = reasoning_hash["summary"]?.try(&.as_s?)
              reasoning_value = reasoning_value.with_summary_level(ReasoningSummaryLevel.from_wire(summary))
            end
            if mode = reasoning_hash["mode"]?.try(&.as_s?)
              reasoning_value = reasoning_value.with_mode(ReasoningMode.from_wire(mode))
            end
            if context = reasoning_hash["context"]?.try(&.as_s?)
              reasoning_value = reasoning_value.with_context(ReasoningContext.from_wire(context))
            end
            reasoning_value
          end

          text = hash["text"]?.try(&.as_h?).try do |text_hash|
            format_hash = text_hash["format"]?.try(&.as_h?)
            if format_hash && format_hash["type"]?.try(&.as_s?) == "json_schema"
              TextConfig.structured_output(
                format_hash["name"].as_s,
                format_hash["schema"],
              )
            else
              TextConfig.new(TextFormat.text)
            end
          end

          new(
            background: hash["background"]?.try(&.as_bool?),
            text: text,
            include: include_values,
            top_p: hash["top_p"]?.try(&.as_f?),
            truncation: hash["truncation"]?.try(&.as_s?).try { |wire_value| TruncationStrategy.from_wire(wire_value) },
            user: hash["user"]?.try(&.as_s?),
            prompt_cache_key: hash["prompt_cache_key"]?.try(&.as_s?),
            prompt_cache_retention: hash["prompt_cache_retention"]?.try(&.as_s?),
            metadata: hash["metadata"]?.try(&.as_h?) || {} of String => JSON::Any,
            parallel_tool_calls: hash["parallel_tool_calls"]?.try(&.as_bool?),
            previous_response_id: hash["previous_response_id"]?.try(&.as_s?),
            reasoning: reasoning,
            service_tier: hash["service_tier"]?.try(&.as_s?).try { |wire_value| OpenAIServiceTier.from_wire(wire_value) },
            store: hash["store"]?.try(&.as_bool?),
          )
        end

        # Record whether the gateway stores the turn.
        def with_store(store : Bool) : self
          self.class.new(
            background: @background,
            text: @text,
            include: @include,
            top_p: @top_p,
            truncation: @truncation,
            user: @user,
            prompt_cache_key: @prompt_cache_key,
            prompt_cache_retention: @prompt_cache_retention,
            metadata: @metadata,
            parallel_tool_calls: @parallel_tool_calls,
            previous_response_id: @previous_response_id,
            reasoning: @reasoning,
            service_tier: @service_tier,
            store: store,
          )
        end

        # Ask for the encrypted reasoning payload whatever the reasoning
        # settings are, for a gateway that stores nothing to replay from.
        def ensure_encrypted_reasoning_include : self
          values = @include.try(&.dup) || [] of Include
          return self if values.includes?(Include::ReasoningEncryptedContent)
          values << Include::ReasoningEncryptedContent
          with_include(values)
        end

        private def with_include(values : Array(Include)) : self
          self.class.new(
            background: @background,
            text: @text,
            include: values,
            top_p: @top_p,
            truncation: @truncation,
            user: @user,
            prompt_cache_key: @prompt_cache_key,
            prompt_cache_retention: @prompt_cache_retention,
            metadata: @metadata,
            parallel_tool_calls: @parallel_tool_calls,
            previous_response_id: @previous_response_id,
            reasoning: @reasoning,
            service_tier: @service_tier,
            store: @store,
          )
        end

        def ensure_reasoning_include : self
          return self unless @reasoning

          values = @include.try(&.dup) || [] of Include
          unless values.includes?(Include::ReasoningEncryptedContent)
            values << Include::ReasoningEncryptedContent
          end
          self.class.new(
            background: @background,
            text: @text,
            include: values,
            top_p: @top_p,
            truncation: @truncation,
            user: @user,
            prompt_cache_key: @prompt_cache_key,
            prompt_cache_retention: @prompt_cache_retention,
            metadata: @metadata,
            parallel_tool_calls: @parallel_tool_calls,
            previous_response_id: @previous_response_id,
            reasoning: @reasoning,
            service_tier: @service_tier,
            store: @store,
          )
        end

        def with_text(text : TextConfig) : self
          self.class.new(
            background: @background,
            text: text,
            include: @include,
            top_p: @top_p,
            truncation: @truncation,
            user: @user,
            prompt_cache_key: @prompt_cache_key,
            prompt_cache_retention: @prompt_cache_retention,
            metadata: @metadata,
            parallel_tool_calls: @parallel_tool_calls,
            previous_response_id: @previous_response_id,
            reasoning: @reasoning,
            service_tier: @service_tier,
            store: @store,
          )
        end

        # The parameters a websocket turn carries: no background job (a socket
        # turn is in flight by definition), and the session's previous response
        # id unless the caller already named one.
        def for_websocket_turn(previous_response_id : String?) : self
          self.class.new(
            background: nil,
            text: @text,
            include: @include,
            top_p: @top_p,
            truncation: @truncation,
            user: @user,
            prompt_cache_key: @prompt_cache_key,
            prompt_cache_retention: @prompt_cache_retention,
            metadata: @metadata,
            parallel_tool_calls: @parallel_tool_calls,
            previous_response_id: @previous_response_id || previous_response_id,
            reasoning: @reasoning,
            service_tier: @service_tier,
            store: @store,
          )
        end

        def with_reasoning(reasoning : Reasoning) : self
          self.class.new(
            background: @background,
            text: @text,
            include: @include,
            top_p: @top_p,
            truncation: @truncation,
            user: @user,
            prompt_cache_key: @prompt_cache_key,
            prompt_cache_retention: @prompt_cache_retention,
            metadata: @metadata,
            parallel_tool_calls: @parallel_tool_calls,
            previous_response_id: @previous_response_id,
            reasoning: reasoning,
            service_tier: @service_tier,
            store: @store,
          )
        end

        def to_json_value : JSON::Any
          value = {} of String => JSON::Any
          append_scalar(value, "background", @background)
          append_text(value)
          append_include(value)
          append_scalar(value, "top_p", @top_p)
          append_wire_enum(value, "truncation", @truncation)
          append_scalar(value, "user", @user)
          append_scalar(value, "prompt_cache_key", @prompt_cache_key)
          append_scalar(value, "prompt_cache_retention", @prompt_cache_retention)
          append_metadata(value)
          append_scalar(value, "parallel_tool_calls", @parallel_tool_calls)
          append_scalar(value, "previous_response_id", @previous_response_id)
          append_reasoning(value)
          append_wire_enum(value, "service_tier", @service_tier)
          append_scalar(value, "store", @store)
          JSON.parse(value.to_json)
        end

        private def self.include_from_wire?(value : String) : Include?
          case value
          when "file_search_call.results"
            Include::FileSearchCallResults
          when "message.input_image.image_url"
            Include::MessageInputImageImageUrl
          when "computer_call.output.image_url"
            Include::ComputerCallOutputOutputImageUrl
          when "reasoning.encrypted_content"
            Include::ReasoningEncryptedContent
          when "code_interpreter_call.outputs"
            Include::CodeInterpreterCallOutputs
          end
        end

        private def append_text(value : Hash(String, JSON::Any))
          if text = @text
            value["text"] = text.to_json_value
          end
        end

        private def append_include(value : Hash(String, JSON::Any))
          if include_values = @include
            unless include_values.empty?
              value["include"] = JSON.parse(include_values.map(&.to_wire).to_json)
            end
          end
        end

        private def append_metadata(value : Hash(String, JSON::Any))
          unless @metadata.empty?
            value["metadata"] = JSON.parse(@metadata.to_json)
          end
        end

        private def append_reasoning(value : Hash(String, JSON::Any))
          if reasoning = @reasoning
            value["reasoning"] = reasoning.to_json_value
          end
        end

        private def append_scalar(value : Hash(String, JSON::Any), key : String, scalar : Bool?)
          value[key] = JSON::Any.new(scalar) unless scalar.nil?
        end

        private def append_scalar(value : Hash(String, JSON::Any), key : String, scalar : Float64?)
          value[key] = JSON::Any.new(scalar) unless scalar.nil?
        end

        private def append_scalar(value : Hash(String, JSON::Any), key : String, scalar : String?)
          value[key] = JSON::Any.new(scalar) unless scalar.nil?
        end

        private def append_wire_enum(value : Hash(String, JSON::Any), key : String, enum_value : TruncationStrategy?)
          if enum_value
            value[key] = JSON::Any.new(enum_value.to_wire)
          end
        end

        private def append_wire_enum(value : Hash(String, JSON::Any), key : String, enum_value : OpenAIServiceTier?)
          if enum_value
            value[key] = JSON::Any.new(enum_value.to_wire)
          end
        end
      end

      struct ResponsesUsage
        include JSON::Serializable

        struct InputTokensDetails
          include JSON::Serializable

          @[JSON::Field(key: "cached_tokens")]
          getter cached_tokens : Int64
          # Input tokens written to the prompt cache, part of `input_tokens`;
          # absent when the model reports no cache writes (upstream #2631).
          @[JSON::Field(key: "cache_write_tokens")]
          getter cache_write_tokens : Int64? = nil

          def initialize(@cached_tokens : Int64 = 0_i64, @cache_write_tokens : Int64? = nil)
          end

          def +(other : self) : self
            writes = if (lhs = @cache_write_tokens) && (rhs = other.cache_write_tokens)
                       lhs + rhs
                     else
                       @cache_write_tokens || other.cache_write_tokens
                     end
            self.class.new(@cached_tokens + other.cached_tokens, writes)
          end
        end

        struct OutputTokensDetails
          include JSON::Serializable

          @[JSON::Field(key: "reasoning_tokens")]
          getter reasoning_tokens : Int64

          def initialize(@reasoning_tokens : Int64 = 0_i64)
          end

          def +(other : self) : self
            self.class.new(@reasoning_tokens + other.reasoning_tokens)
          end
        end

        @[JSON::Field(key: "input_tokens")]
        getter input_tokens : Int64
        @[JSON::Field(key: "input_tokens_details")]
        getter input_tokens_details : InputTokensDetails?
        @[JSON::Field(key: "output_tokens")]
        getter output_tokens : Int64
        @[JSON::Field(key: "output_tokens_details")]
        getter output_tokens_details : OutputTokensDetails?
        @[JSON::Field(key: "total_tokens")]
        getter total_tokens : Int64

        def initialize(
          @input_tokens : Int64 = 0_i64,
          @input_tokens_details : InputTokensDetails? = nil,
          @output_tokens : Int64 = 0_i64,
          @output_tokens_details : OutputTokensDetails? = nil,
          @total_tokens : Int64 = 0_i64,
        )
        end

        def to_crig_usage : Crig::Completion::Usage
          Crig::Completion::Usage.new(
            input_tokens: @input_tokens,
            output_tokens: @output_tokens,
            total_tokens: @total_tokens,
            cached_input_tokens: @input_tokens_details.try(&.cached_tokens) || 0_i64,
            cache_creation_input_tokens: @input_tokens_details.try(&.cache_write_tokens) || 0_i64,
            reasoning_tokens: @output_tokens_details.try(&.reasoning_tokens) || 0_i64,
          )
        end

        def +(other : self) : self
          self.class.new(
            input_tokens: @input_tokens + other.input_tokens,
            input_tokens_details: add_optional_details(@input_tokens_details, other.input_tokens_details),
            output_tokens: @output_tokens + other.output_tokens,
            output_tokens_details: add_optional_details(@output_tokens_details, other.output_tokens_details),
            total_tokens: @total_tokens + other.total_tokens,
          )
        end

        private def add_optional_details(left : T?, right : T?) : T? forall T
          case {left, right}
          when {T, T}
            left_value = left || raise "unreachable: left details missing"
            right_value = right || raise "unreachable: right details missing"
            left_value + right_value
          when {T, Nil} then left
          when {Nil, T} then right
          when {Nil, Nil}
            nil
          end
        end
      end

      enum Role
        User
        Assistant
        System

        def to_wire : String
          to_s.downcase
        end
      end

      enum ToolStatus
        InProgress
        Completed
        Incomplete

        def to_wire : String
          case self
          in .in_progress?
            "in_progress"
          in .completed?
            "completed"
          in .incomplete?
            "incomplete"
          end
        end
      end

      module ToolStatusConverter
        def self.from_json(pull : JSON::PullParser) : ToolStatus
          ToolStatus.parse(pull.read_string.camelcase)
        end

        def self.to_json(value : ToolStatus, json : JSON::Builder)
          json.string(value.to_wire)
        end
      end

      module ResponseObjectConverter
        def self.from_json(pull : JSON::PullParser) : ResponseObject
          ResponseObject.parse(pull.read_string.camelcase)
        end

        def self.to_json(value : ResponseObject, json : JSON::Builder)
          json.string(value.to_wire)
        end
      end

      module ResponseStatusConverter
        def self.from_json(pull : JSON::PullParser) : ResponseStatus
          ResponseStatus.from_wire(pull.read_string)
        end

        def self.to_json(value : ResponseStatus, json : JSON::Builder)
          json.string(value.to_wire)
        end
      end

      module OutputConverter
        def self.from_json(pull : JSON::PullParser) : Output
          Output.from_json_value(JSON::Any.new(pull))
        end

        def self.to_json(value : Output, json : JSON::Builder)
          value.to_json_value.to_json(json)
        end
      end

      enum ResponseObject
        Response

        def to_wire : String
          "response"
        end
      end

      struct ResponseStatus
        enum Kind
          InProgress
          Completed
          Failed
          Cancelled
          Queued
          Incomplete
          Other
        end

        InProgress = new(Kind::InProgress)
        Completed  = new(Kind::Completed)
        Failed     = new(Kind::Failed)
        Cancelled  = new(Kind::Cancelled)
        Queued     = new(Kind::Queued)
        Incomplete = new(Kind::Incomplete)

        getter kind : Kind
        getter other : String?

        def initialize(@kind : Kind, @other : String? = nil)
        end

        def self.from_wire(value : String) : self
          case value
          when "in_progress" then InProgress
          when "completed"   then Completed
          when "failed"      then Failed
          when "cancelled"   then Cancelled
          when "queued"      then Queued
          when "incomplete"  then Incomplete
          else                    new(Kind::Other, value)
          end
        end

        def to_wire : String
          case @kind
          in .in_progress? then "in_progress"
          in .completed?   then "completed"
          in .failed?      then "failed"
          in .cancelled?   then "cancelled"
          in .queued?      then "queued"
          in .incomplete?  then "incomplete"
          in .other?       then @other || ""
          end
        end

        def in_progress? : Bool
          @kind.in_progress?
        end

        def completed? : Bool
          @kind.completed?
        end

        def failed? : Bool
          @kind.failed?
        end

        def cancelled? : Bool
          @kind.cancelled?
        end

        def queued? : Bool
          @kind.queued?
        end

        def incomplete? : Bool
          @kind.incomplete?
        end

        def other? : Bool
          @kind.other?
        end
      end

      struct IncompleteDetailsReason
        include JSON::Serializable

        getter reason : String

        def initialize(@reason : String = "")
        end
      end

      # Builds a reasoning item's blocks in summary, text, signature and
      # encrypted-content order (upstream `reasoning_content_blocks`). Empty
      # encrypted content contributes no block, and the signature signs the last
      # text block — or an empty one when the item carried no text.
      def self.reasoning_content_blocks(
        summary : Array(String),
        content : Array(String),
        encrypted_content : String?,
        signature : String?,
      ) : Array(Crig::Completion::ReasoningContent)
        blocks = summary.map { |text| Crig::Completion::ReasoningContent.summary(text) }
        blocks.concat(content.map { |text| Crig::Completion::ReasoningContent.text(text) })
        if signature
          last_text = blocks.rindex(&.kind.text?)
          if last_text
            blocks[last_text] = Crig::Completion::ReasoningContent.text(blocks[last_text].text || "", signature)
          else
            blocks << Crig::Completion::ReasoningContent.text("", signature)
          end
        end
        if encrypted_content && !encrypted_content.empty?
          blocks << Crig::Completion::ReasoningContent.encrypted(encrypted_content)
        end
        blocks
      end

      def self.finish_reason_for(
        status : ResponseStatus,
        incomplete_details : IncompleteDetailsReason?,
      ) : Crig::Completion::FinishReason?
        return Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop) if status.completed?
        return unless status.failed? || status.cancelled? || status.incomplete? || status.other?

        reason = if status.incomplete?
                   incomplete_details.try(&.reason).try(&.presence) || status.to_wire
                 else
                   status.to_wire
                 end
        case reason
        when "max_output_tokens"
          Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)
        else
          Crig::Completion::FinishReason.from_wire(reason)
        end
      end

      struct ResponseError
        include JSON::Serializable

        getter code : String
        getter message : String

        def initialize(@code : String = "", @message : String = "")
        end
      end

      struct CompletionResponsePayload
        include JSON::Serializable
        include JSON::Serializable::Unmapped

        getter id : String
        @[JSON::Field(converter: Crig::Providers::OpenAI::ResponseObjectConverter)]
        getter object : ResponseObject
        @[JSON::Field(key: "created_at")]
        getter created_at : Int64
        @[JSON::Field(converter: Crig::Providers::OpenAI::ResponseStatusConverter)]
        getter status : ResponseStatus
        getter error : ResponseError?
        @[JSON::Field(key: "incomplete_details")]
        getter incomplete_details : IncompleteDetailsReason?
        getter instructions : String?
        @[JSON::Field(key: "max_output_tokens")]
        getter max_output_tokens : Int64?
        getter model : String
        getter usage : ResponsesUsage?
        @[JSON::Field(converter: JSON::ArrayConverter(Crig::Providers::OpenAI::OutputConverter))]
        getter output : Array(Output)
        getter tools : Array(ResponsesToolDefinition) = [] of ResponsesToolDefinition

        def initialize(
          @id : String,
          @object : ResponseObject,
          @created_at : Int64,
          @status : ResponseStatus,
          @error : ResponseError? = nil,
          @incomplete_details : IncompleteDetailsReason? = nil,
          @instructions : String? = nil,
          @max_output_tokens : Int64? = nil,
          @model : String = "",
          @usage : ResponsesUsage? = nil,
          @output : Array(Output) = [] of Output,
          @tools : Array(ResponsesToolDefinition) = [] of ResponsesToolDefinition,
        )
        end

        def additional_parameters : JSON::Any
          JSON.parse(json_unmapped.to_json)
        end

        def reasoning_metadata : JSON::Any?
          reasoning = json_unmapped["reasoning"]?
          reasoning if reasoning.try(&.as_h?)
        end

        def provider_reasoning : String?
          json_unmapped["reasoning"]?.try(&.as_s?)
        end

        # A Responses reply's top-level `reasoning` field is provider output,
        # not the similarly named request configuration. Compatible providers
        # may send either a string or an object. Keep only those documented
        # shapes on replay; JSON scalars and arrays are tolerated on input but
        # deliberately omitted when serializing, matching rig-core.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "id", @id
            json.field "object", @object.to_wire
            json.field "created_at", @created_at
            json.field "status", @status.to_wire
            write_optional_json_field(json, "error", @error)
            write_optional_json_field(json, "incomplete_details", @incomplete_details)
            json.field "instructions", @instructions
            json.field "max_output_tokens", @max_output_tokens
            json.field "model", @model
            if reasoning = provider_reasoning
              json.field "reasoning", reasoning
            elsif metadata = reasoning_metadata
              json.field "reasoning" do
                metadata.to_json(json)
              end
            end
            write_optional_json_field(json, "usage", @usage)
            json.field "output" do
              json.array do
                @output.each(&.to_json_value.to_json(json))
              end
            end
            json.field "tools" do
              json.array do
                @tools.each(&.to_json_value.to_json(json))
              end
            end
            json_unmapped.each do |key, value|
              next if key == "reasoning"

              json.field key do
                value.to_json(json)
              end
            end
          end
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end

        private def write_optional_json_field(json : JSON::Builder, key : String, value : JSON::Serializable?)
          json.field key do
            if value
              value.to_json(json)
            else
              json.null
            end
          end
        end

        def to_completion_response(provider : String = "openai") : Crig::Completion::CompletionResponse(JSON::Any)
          several_message_items = @output.count(&.kind.message?) > 1
          content = [] of Crig::Completion::AssistantContent
          @output.each do |item|
            if message = item.message
              message.content.each do |wire_content|
                content << stamp_message_phase(wire_content.to_completion_content, message, several_message_items)
              end
            else
              content.concat(item.to_assistant_content)
            end
          end
          has_structured_reasoning = @output.any?(&.kind.reasoning?)
          if reasoning = provider_reasoning
            content.unshift(Crig::Completion::AssistantContent.reasoning(reasoning)) unless reasoning.empty? || has_structured_reasoning
          end

          raise Crig::ProviderError.response("Response contained no parts") if content.empty? && !@status.incomplete?
          raise Crig::ProviderError.response("Response contained no message or tool call (empty)") if content.empty? && !@status.incomplete?

          Crig::Completion::CompletionResponse(JSON::Any).new(
            content,
            @usage.try(&.to_crig_usage) || Crig::Completion::Usage.new,
            to_json_value,
            message_id: @output.compact_map(&.message_id).first?,
            response_id: @id,
            model: @model.presence,
            finish_reason: OpenAI.finish_reason_for(@status, @incomplete_details),
            provider: provider,
          )
        end

        # Stamp a message item's `phase`, and its `message_id` when the reply
        # carries several message items, onto each text block's own-wire
        # extras so a follow-up replay can resend each item as itself
        # (upstream #2269, #2639).
        private def stamp_message_phase(
          block : Crig::Completion::AssistantContent,
          message : OutputMessage,
          several_message_items : Bool,
        ) : Crig::Completion::AssistantContent
          return block unless block.kind.text?

          text = block.text
          return block unless text

          inner = text.additional_params.try do |params|
            params.as_h?.try { |fields| fields[OPENAI_RESPONSES_EXTRAS_KEY]?.try(&.as_h?) }
          end || {} of String => JSON::Any
          inner = inner.dup
          if phase = message.phase
            inner["phase"] = JSON::Any.new(phase)
          end
          if several_message_items && !message.id.empty?
            inner["message_id"] = JSON::Any.new(message.id)
          end
          return block if inner.empty?

          merged = text.additional_params.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
          merged[OPENAI_RESPONSES_EXTRAS_KEY] = JSON.parse(inner.to_json)
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Text,
            text: Crig::Completion::Text.new(text.text, JSON.parse(merged.to_json)),
          )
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
            name: tool.name,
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

      enum OutputRole
        Assistant

        def to_wire : String
          "assistant"
        end
      end

      module OutputRoleConverter
        def self.from_json(pull : JSON::PullParser) : OutputRole
          OutputRole.parse(pull.read_string.camelcase)
        end

        def self.to_json(value : OutputRole, json : JSON::Builder)
          json.string(value.to_wire)
        end
      end

      struct OutputMessage
        include JSON::Serializable

        getter id : String
        @[JSON::Field(converter: Crig::Providers::OpenAI::OutputRoleConverter)]
        getter role : OutputRole
        @[JSON::Field(converter: Crig::Providers::OpenAI::ResponseStatusConverter)]
        getter status : ResponseStatus
        getter content : Array(AssistantContent)
        getter phase : String?

        def initialize(
          @id : String,
          @role : OutputRole,
          @status : ResponseStatus,
          @content : Array(AssistantContent),
          @phase : String? = nil,
        )
        end
      end

      struct OutputReasoning
        include JSON::Serializable

        getter id : String
        getter summary : Array(ReasoningSummary)
        # The item's visible reasoning text (`reasoning_text` blocks), which a
        # gateway may state instead of, or beside, its summaries.
        getter content : Array(ReasoningText) = [] of ReasoningText
        @[JSON::Field(key: "encrypted_content")]
        getter encrypted_content : String?
        # The upstream's signature over the reasoning text, which a gateway
        # (OpenRouter relaying Claude) returns beside it and needs back.
        getter signature : String?
        @[JSON::Field(converter: Crig::Providers::OpenAI::ToolStatusConverter)]
        getter status : ToolStatus?

        def initialize(
          @id : String,
          @summary : Array(ReasoningSummary),
          @content : Array(ReasoningText) = [] of ReasoningText,
          @encrypted_content : String? = nil,
          @signature : String? = nil,
          @status : ToolStatus? = nil,
        )
        end

        def to_completion_content : Crig::Completion::AssistantContent
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Reasoning,
            reasoning: Crig::Completion::Reasoning.new(
              OpenAI.reasoning_content_blocks(
                @summary.map(&.text),
                @content.map(&.text),
                @encrypted_content,
                @signature,
              ),
              @id,
            ),
          )
        end
      end

      # One `reasoning_text` block a reasoning item states.
      struct ReasoningText
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter type : String = "reasoning_text"
        getter text : String

        def initialize(@text : String)
        end
      end

      struct Output
        enum Kind
          Message
          FunctionCall
          Reasoning
          Compaction
          Unknown
        end

        getter kind : Kind
        getter message : OutputMessage?
        getter function_call : OutputFunctionCall?
        getter reasoning : OutputReasoning?
        getter compaction : JSON::Any?
        getter raw_value : JSON::Any?

        def initialize(
          @kind : Kind,
          @message : OutputMessage? = nil,
          @function_call : OutputFunctionCall? = nil,
          @reasoning : OutputReasoning? = nil,
          @compaction : JSON::Any? = nil,
          @raw_value : JSON::Any? = nil,
        )
        end

        def self.from_json_value(value : JSON::Any) : self
          case value["type"]?
          when "message"
            new(Kind::Message, message: OutputMessage.from_json(value.to_json))
          when "function_call"
            new(Kind::FunctionCall, function_call: OutputFunctionCall.from_json(value.to_json))
          when "reasoning"
            new(Kind::Reasoning, reasoning: OutputReasoning.from_json(value.to_json))
          when "compaction"
            new(Kind::Compaction, compaction: compaction_fields(value))
          else
            new(Kind::Unknown, raw_value: value)
          end
        end

        # An opaque compaction item, as returned by `/responses/compact`.
        # Every field other than `type` is preserved verbatim so a stateless
        # client can replay the compacted window (upstream #2269).
        private def self.compaction_fields(value : JSON::Any) : JSON::Any
          fields = value.as_h?.try(&.dup) || {} of String => JSON::Any
          fields.delete("type")
          JSON.parse(fields.to_json)
        end

        def to_json_value : JSON::Any
          case @kind
          in .message?
            message = @message || raise Crig::EncodeError.request("Missing OpenAI output message")
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "message"
                json.field "id", message.id
                json.field "role", message.role.to_wire
                json.field "status", message.status.to_wire
                if phase = message.phase
                  json.field "phase", phase
                end
                json.field "content" do
                  json.array do
                    message.content.each do |content|
                      content.to_json_value.to_json(json)
                    end
                  end
                end
              end
            end
          in .function_call?
            function_call = @function_call || raise Crig::EncodeError.request("Missing OpenAI output function call")
            function_call.to_json_value
          in .reasoning?
            reasoning = @reasoning || raise Crig::EncodeError.request("Missing OpenAI output reasoning")
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "reasoning"
                json.field "id", reasoning.id
                json.field "summary" do
                  json.array do
                    reasoning.summary.each do |summary|
                      summary.to_json_value.to_json(json)
                    end
                  end
                end
                json.field "encrypted_content", reasoning.encrypted_content
                json.field "status", reasoning.status.try(&.to_wire)
              end
            end
          in .compaction?
            fields = (@compaction || JSON.parse("{}")).as_h?.try(&.dup) || {} of String => JSON::Any
            fields["type"] = JSON::Any.new("compaction")
            JSON.parse(fields.to_json)
          in .unknown?
            raw_value = @raw_value || raise Crig::EncodeError.request("Missing raw value for unknown output")
            raw_value
          end
        end

        def to_assistant_content : Array(Crig::Completion::AssistantContent)
          case @kind
          in .message?
            message = @message || raise Crig::ProviderError.response("Missing OpenAI output message")
            message.content.map(&.to_completion_content)
          in .function_call?
            function_call = @function_call || raise Crig::ProviderError.response("Missing OpenAI output function call")
            # Arguments are parsed at consumption time, as the stream parses
            # them (upstream `FunctionCallArguments::parse`). A restatement
            # whose bytes do not parse is no call: upstream closes it with
            # `IfMalformed::Drop`, so a truncated item never becomes a tool
            # call.
            arguments = parsed_function_arguments(function_call.arguments)
            return [] of Crig::Completion::AssistantContent unless arguments

            [Crig::Completion::AssistantContent.tool_call_with_call_id(
              function_call.id,
              function_call.call_id,
              function_call.name,
              arguments,
            )]
          in .reasoning?
            reasoning = @reasoning || raise Crig::ProviderError.response("Missing OpenAI output reasoning")
            [reasoning.to_completion_content]
          in .compaction?, .unknown?
            [] of Crig::Completion::AssistantContent
          end
        end

        def message_id : String?
          if message = @message
            message.id
          end
        end

        # A function call's arguments as the JSON the model reads, or nil when
        # the wire bytes do not parse (upstream `FunctionCallArguments::parse`
        # over an empty string yields `{}`).
        private def parsed_function_arguments(arguments : JSON::Any) : JSON::Any?
          if text = arguments.as_s?
            Crig::JSONUtils.parse_tool_arguments(text)
          else
            arguments
          end
        rescue JSON::ParseException
          nil
        end
      end

      struct ReasoningSummary
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter type : String = "summary_text"
        getter text : String

        def initialize(@text : String)
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end
      end

      enum ToolResultContentType
        Text
        ImageUrl

        def to_wire : String
          case self
          in Text     then "text"
          in ImageUrl then "image_url"
          end
        end
      end

      # A Responses input reasoning item (upstream `OpenAIReasoning`, #2269):
      # the reasoning's text as `reasoning_text` content, its summaries, the
      # last text signature, and one opaque encrypted/redacted payload. A
      # signature-only block replays without any content.
      struct OpenAIReasoning
        getter type : String = "reasoning"
        getter id : String
        getter summary : Array(ReasoningSummary)
        getter content : Array(String)
        getter encrypted_content : String?
        getter signature : String?
        getter status : ToolStatus?

        def initialize(
          @id : String,
          @summary : Array(ReasoningSummary) = [] of ReasoningSummary,
          @content : Array(String) = [] of String,
          @encrypted_content : String? = nil,
          @signature : String? = nil,
          @status : ToolStatus? = nil,
        )
        end

        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          fields["type"] = JSON::Any.new(@type)
          fields["id"] = JSON::Any.new(@id)
          fields["summary"] = JSON.parse(@summary.map(&.to_json_value).to_json)
          unless @content.empty?
            fields["content"] = JSON.parse(@content.map { |text| {"type" => "reasoning_text", "text" => text} }.to_json)
          end
          if encrypted = @encrypted_content
            fields["encrypted_content"] = JSON::Any.new(encrypted)
          end
          if signature = @signature
            fields["signature"] = JSON::Any.new(signature)
          end
          if status = @status
            fields["status"] = JSON::Any.new(status.to_wire)
          end
          JSON.parse(fields.to_json)
        end

        def self.from_json(string : String) : self
          from_json_value(JSON.parse(string))
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          summary = (hash["summary"]?.try(&.as_a?) || [] of JSON::Any).map { |entry| ReasoningSummary.from_json(entry.to_json) }
          content = (hash["content"]?.try(&.as_a?) || [] of JSON::Any).compact_map do |entry|
            case entry.raw
            when String then entry.as_s
            when Hash   then entry["text"]?.try(&.as_s?)
            end
          end
          status = hash["status"]?.try(&.as_s?).try { |name| ToolStatus.parse(name.camelcase) }
          new(
            id: hash["id"].as_s,
            summary: summary,
            content: content,
            encrypted_content: hash["encrypted_content"]?.try(&.as_s?),
            signature: hash["signature"]?.try(&.as_s?),
            status: status,
          )
        end

        def self.from_core(reasoning : Crig::Completion::Reasoning) : self?
          # Reasoning without a provider item id cannot be replayed.
          id = reasoning.id
          return unless id

          summary = [] of ReasoningSummary
          content = [] of String
          encrypted_content = nil.as(String?)
          text_signature = nil.as(String?)
          reasoning.content.each do |block|
            case block.kind
            in .text?
              text = block.text || ""
              signature = block.signature
              # An empty block that only carries the signature adds no text.
              content << text unless text.empty? && signature
              # A signature covers the reasoning before it, so the last one is
              # the item's, matching where decoding puts it.
              text_signature = signature if signature
            in .summary?
              summary << ReasoningSummary.new(block.summary || "")
            in .encrypted?, .redacted?
              encrypted_content ||= block.data
            end
          end

          new(id, summary, content, encrypted_content, text_signature)
        end
      end

      struct OutputFunctionCall
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter type : String = "function_call"
        getter arguments : JSON::Any
        @[JSON::Field(key: "call_id")]
        getter call_id : String
        getter id : String
        getter name : String
        @[JSON::Field(converter: Crig::Providers::OpenAI::ToolStatusConverter)]
        getter status : ToolStatus

        def initialize(
          @arguments : JSON::Any,
          @call_id : String,
          @id : String,
          @name : String,
          @status : ToolStatus = ToolStatus::Completed,
        )
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end

        # Write the `id` only when it is a native `fc_…` item id (upstream
        # `skip_serializing_if = "is_not_function_call_item_id"`): the Responses
        # API rejects a `function_call` input whose id was minted elsewhere (by
        # rig's agent loop or another provider), so such a call travels paired
        # with its output by `call_id` alone.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "type", @type
            json.field "arguments" do
              @arguments.to_json(json)
            end
            json.field "call_id", @call_id
            json.field "id", @id if @id.starts_with?("fc_")
            json.field "name", @name
            json.field "status", @status.to_wire
          end
        end
      end

      struct ToolResult
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter type : String = "function_call_output"
        @[JSON::Field(key: "call_id")]
        getter call_id : String
        getter status : ToolStatus
        getter output_content : Array(JSON::Any)?

        @[JSON::Field(ignore: true)]
        getter output : String?

        def initialize(
          @call_id : String,
          output : String? = nil,
          @status : ToolStatus = ToolStatus::Completed,
          @output_content : Array(JSON::Any)? = nil,
        )
          @output = output
        end

        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "function_call_output"
              json.field "call_id", @call_id
              if content = @output_content
                json.field "output" do
                  json.array do
                    # ameba:disable Style/VerboseBlock
                    content.each { |entry| entry.to_json(json) }
                  end
                end
              elsif text = @output
                json.field "output", text
              end
              json.field "status", @status.to_wire
            end
          end
        end
      end

      struct InputAudio
        getter data : String
        getter format : String

        def initialize(@data : String, @format : String)
        end

        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "input_audio" do
                json.object do
                  json.field "data", @data
                  json.field "format", @format
                end
              end
              json.field "type", "audio"
            end
          end
        end
      end

      struct SystemContent
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter type : String = "input_text"
        getter text : String

        def initialize(@text : String)
        end

        def self.text(text : String) : self
          new(text)
        end

        def self.from_string(text : String) : self
          new(text)
        end

        def self.from_json_value(value : JSON::Any) : self
          from_json(value.to_json)
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end
      end

      struct UserContent
        enum Kind
          InputText
          InputImage
          InputFile
          Audio
          ToolResult
        end

        getter kind : Kind
        getter text : String?
        getter image_url : String?
        getter detail : String?
        getter file_url : String?
        getter file_data : String?
        getter file_id : String?
        getter filename : String?
        getter input_audio : InputAudio?
        getter tool_call_id : String?
        getter output : String?

        def initialize(
          @kind : Kind,
          @text : String? = nil,
          @image_url : String? = nil,
          @detail : String? = nil,
          @file_url : String? = nil,
          @file_data : String? = nil,
          @file_id : String? = nil,
          @filename : String? = nil,
          @input_audio : InputAudio? = nil,
          @tool_call_id : String? = nil,
          @output : String? = nil,
        )
        end

        def self.text(text : String) : self
          new(Kind::InputText, text: text)
        end

        def self.from_string(text : String) : self
          text(text)
        end

        def self.image(image_url : String, detail : String = "auto") : self
          new(Kind::InputImage, image_url: image_url, detail: detail)
        end

        def self.file(file_url : String? = nil, file_data : String? = nil, file_id : String? = nil, filename : String? = nil) : self
          new(Kind::InputFile, file_url: file_url, file_data: file_data, file_id: file_id, filename: filename)
        end

        def self.audio(input_audio : InputAudio) : self
          new(Kind::Audio, input_audio: input_audio)
        end

        def self.tool_result(tool_call_id : String, output : String) : self
          new(Kind::ToolResult, tool_call_id: tool_call_id, output: output)
        end

        def self.from_json_value(value : JSON::Any) : self
          case value["type"].as_s
          when "input_text"
            text(value["text"].as_s)
          when "input_image"
            image(value["image_url"].as_s, value["detail"]?.try(&.as_s?) || "auto")
          when "input_file"
            file(
              file_url: value["file_url"]?.try(&.as_s?),
              file_data: value["file_data"]?.try(&.as_s?),
              file_id: value["file_id"]?.try(&.as_s?),
              filename: value["filename"]?.try(&.as_s?),
            )
          when "audio"
            input_audio = value["input_audio"]
            audio(InputAudio.new(
              input_audio["data"].as_s,
              input_audio["format"].as_s,
            ))
          when "tool"
            tool_result(value["tool_call_id"].as_s, value["output"].as_s)
          else
            raise Crig::ProviderError.response("Unsupported OpenAI user content type: #{value["type"].as_s}")
          end
        end

        def to_json_value : JSON::Any
          case @kind
          in .input_text?
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "input_text"
                json.field "text", @text
              end
            end
          in .input_image?
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "input_image"
                json.field "image_url", @image_url
                json.field "detail", @detail || "auto"
              end
            end
          in .input_file?
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "input_file"
                json.field "file_url", @file_url unless @file_url.nil?
                json.field "file_data", @file_data unless @file_data.nil?
                json.field "file_id", @file_id unless @file_id.nil?
                json.field "filename", @filename unless @filename.nil?
              end
            end
          in .audio?
            input_audio = @input_audio || raise Crig::EncodeError.request("Missing OpenAI input audio content")
            input_audio.to_json_value
          in .tool_result?
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "tool"
                json.field "tool_call_id", @tool_call_id
                json.field "output", @output
              end
            end
          end
        end
      end

      struct AssistantContent
        include JSON::Serializable

        enum Kind
          OutputText
          Refusal
        end

        getter kind : Kind
        getter text : String
        getter extras : JSON::Any?

        def initialize(@kind : Kind, @text : String, @extras : JSON::Any? = nil)
        end

        def initialize(pull : JSON::PullParser)
          fields = JSON::Any.new(pull).as_h
          @kind = case fields["type"]?.try(&.as_s?)
                  when "output_text"
                    Kind::OutputText
                  when "refusal"
                    Kind::Refusal
                  when nil
                    raise Crig::ProviderError.response("Missing OpenAI assistant content type")
                  else
                    raise Crig::ProviderError.response("Unsupported OpenAI assistant content type")
                  end
          @text = case @kind
                  in .output_text?
                    fields["text"]?.try(&.as_s?) || ""
                  in .refusal?
                    fields["refusal"]?.try(&.as_s?) || ""
                  end
          @extras = if @kind.output_text?
                      # An empty value carries no information, and the streamed
                      # decode drops it too, so both drivers produce the same
                      # extras (upstream `attach_message_items`).
                      retained = fields.reject do |key, value|
                        key == "type" || key == "text" || empty_extra_value?(value)
                      end
                      retained.empty? ? nil : JSON.parse(retained.to_json)
                    end
        end

        private def empty_extra_value?(value : JSON::Any) : Bool
          return true if value.raw.nil?
          return true if value.as_a?.try(&.empty?)
          value.as_h?.try(&.empty?) == true
        end

        def self.output_text(text : String, extras : JSON::Any? = nil) : self
          new(Kind::OutputText, text, extras)
        end

        def self.refusal(text : String) : self
          new(Kind::Refusal, text)
        end

        def self.from_json_value(value : JSON::Any) : self
          from_json(value.to_json)
        end

        def to_completion_content : Crig::Completion::AssistantContent
          case @kind
          in .output_text?
            additional_params = @extras.try do |extras|
              JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => extras}.to_json)
            end
            Crig::Completion::AssistantContent.text(@text, additional_params)
          in .refusal?
            Crig::Completion::AssistantContent.text(@text)
          end
        end

        def to_json_value : JSON::Any
          case @kind
          in .output_text?
            output = {
              "type" => JSON::Any.new("output_text"),
              "text" => JSON::Any.new(@text),
            }
            additional_params = @extras.try { |extras| JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => extras}.to_json) }
            if output_text_extras = OpenAI.output_text_extras(additional_params)
              if fields = output_text_extras.as_h?
                fields.each { |key, value| output[key] = value }
              end
            end
            JSON.parse(output.to_json)
          in .refusal?
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", "refusal"
                json.field "refusal", @text
              end
            end
          end
        end
      end

      struct AssistantContentType
        enum Kind
          Text
          ToolCall
          Reasoning
        end

        getter kind : Kind
        getter text : AssistantContent?
        getter tool_call : OutputFunctionCall?
        getter reasoning : OpenAIReasoning?

        def initialize(
          @kind : Kind,
          @text : AssistantContent? = nil,
          @tool_call : OutputFunctionCall? = nil,
          @reasoning : OpenAIReasoning? = nil,
        )
        end

        def self.text(text : AssistantContent) : self
          new(Kind::Text, text: text)
        end

        def self.tool_call(tool_call : OutputFunctionCall) : self
          new(Kind::ToolCall, tool_call: tool_call)
        end

        def self.reasoning(reasoning : OpenAIReasoning) : self
          new(Kind::Reasoning, reasoning: reasoning)
        end

        def self.from_json_value(value : JSON::Any) : self
          case value["type"].as_s
          when "output_text", "refusal"
            text(AssistantContent.from_json_value(value))
          when "function_call"
            tool_call(OutputFunctionCall.from_json(value.to_json))
          when "reasoning"
            reasoning(OpenAIReasoning.from_json(value.to_json))
          else
            raise Crig::ProviderError.response("Unsupported OpenAI assistant content type: #{value["type"].as_s}")
          end
        end

        def to_json_value : JSON::Any
          case @kind
          in .text?
            text = @text || raise Crig::EncodeError.request("Missing OpenAI assistant text content")
            text.to_json_value
          in .tool_call?
            tool_call = @tool_call || raise Crig::EncodeError.request("Missing OpenAI assistant tool call content")
            tool_call.to_json_value
          in .reasoning?
            reasoning = @reasoning || raise Crig::EncodeError.request("Missing OpenAI assistant reasoning content")
            reasoning.to_json_value
          end
        end
      end

      struct Message
        enum Kind
          System
          User
          Assistant
          AssistantInput
          ToolResult
        end

        getter kind : Kind
        getter system_content : Array(SystemContent)?
        getter user_content : Array(UserContent)?
        getter assistant_content : Array(AssistantContentType)?
        getter assistant_input : String?
        getter tool_call_id : String?
        getter output : String?
        getter id : String?
        getter name : String?
        getter status : ToolStatus?
        getter phase : String?

        def initialize(
          @kind : Kind,
          @system_content : Array(SystemContent)? = nil,
          @user_content : Array(UserContent)? = nil,
          @assistant_content : Array(AssistantContentType)? = nil,
          @assistant_input : String? = nil,
          @tool_call_id : String? = nil,
          @output : String? = nil,
          @id : String? = nil,
          @name : String? = nil,
          @status : ToolStatus? = nil,
          @phase : String? = nil,
        )
        end

        def self.system(content : String) : self
          new(Kind::System, system_content: [SystemContent.from_string(content)])
        end

        def self.user(content : Array(UserContent)) : self
          new(Kind::User, user_content: content)
        end

        def self.assistant(content : Array(AssistantContentType), id : String, status : ToolStatus = ToolStatus::Completed, phase : String? = nil) : self
          new(Kind::Assistant, assistant_content: content, id: id, status: status, phase: phase)
        end

        def self.assistant_input(content : String) : self
          new(Kind::AssistantInput, assistant_input: content)
        end

        def self.tool_result(tool_call_id : String, output : String) : self
          new(Kind::ToolResult, tool_call_id: tool_call_id, output: output)
        end

        def self.from_json_value(value : JSON::Any) : self
          role = value["role"]?.try(&.as_s?) || "tool"
          case role
          when "developer", "system"
            system_contents = parse_system_contents(value["content"])
            new(Kind::System, system_content: system_contents, name: value["name"]?.try(&.as_s?))
          when "user"
            user_contents = parse_user_contents(value["content"])
            new(Kind::User, user_content: user_contents, name: value["name"]?.try(&.as_s?))
          when "assistant"
            assistant_contents = value["content"].as_a.map { |entry| AssistantContentType.from_json_value(entry) }
            new(
              Kind::Assistant,
              assistant_content: assistant_contents,
              id: value["id"]?.try(&.as_s?),
              name: value["name"]?.try(&.as_s?),
              status: value["status"]?.try(&.as_s?).try { |wire| ToolStatus.parse(wire.camelcase) },
              phase: value["phase"]?.try(&.as_s?),
            )
          when "tool"
            tool_result(value["tool_call_id"].as_s, value["output"].as_s)
          else
            raise Crig::ProviderError.response("Unsupported OpenAI message role: #{role}")
          end
        end

        def role : Role
          case @kind
          in .system?
            Role::System
          in .user?
            Role::User
          in .assistant?
            Role::Assistant
          in .assistant_input?
            Role::Assistant
          in .tool_result?
            Role::User
          end
        end

        def self.from_core_message(message : Crig::Completion::Message) : Array(self)
          case message.role
          in .user?
            from_core_user_message(message)
          in .assistant?
            from_core_assistant_message(message)
          in .system?
            [] of self
          end
        end

        def to_json_value : JSON::Any
          case @kind
          in .system?
            build_message_json(Role::System, (@system_content || [] of SystemContent).map(&.to_json_value))
          in .user?
            build_message_json(Role::User, (@user_content || [] of UserContent).map(&.to_json_value))
          in .assistant?
            build_message_json(Role::Assistant, (@assistant_content || [] of AssistantContentType).map(&.to_json_value))
          in .assistant_input?
            JSON.parse((@assistant_input || "").to_json)
          in .tool_result?
            JSON.parse({
              "type"         => "tool",
              "tool_call_id" => @tool_call_id,
              "output"       => @output,
            }.to_json)
          end
        end

        private def build_message_json(role : Role, content : Array(JSON::Any)) : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "message"
              json.field "role", role.to_wire
              json.field "content" do
                json.array do
                  content.each do |entry|
                    entry.to_json(json)
                  end
                end
              end
              if id = @id
                json.field "id", id unless id.empty?
              end
              if name = @name
                json.field "name", name
              end
              if status = @status
                json.field "status", status.to_wire
              end
              if phase = @phase
                json.field "phase", phase
              end
            end
          end
        end

        private def self.parse_system_contents(value : JSON::Any) : Array(SystemContent)
          if text = value.as_s?
            [SystemContent.from_string(text)]
          else
            value.as_a.map { |entry| SystemContent.from_json_value(entry) }
          end
        end

        private def self.parse_user_contents(value : JSON::Any) : Array(UserContent)
          if text = value.as_s?
            [UserContent.from_string(text)]
          else
            value.as_a.map { |entry| UserContent.from_json_value(entry) }
          end
        end

        private def self.from_core_user_message(message : Crig::Completion::Message) : Array(self)
          user_contents = message.content.to_a.compact_map(&.as?(Crig::Completion::UserContent))
          tool_results, other_contents = user_contents.partition(&.kind.tool_result?)

          if !tool_results.empty?
            return tool_results.map do |content|
              tool_result = content.tool_result || raise Crig::EncodeError.request("Missing tool result content")
              entry = tool_result.content.first
              output = entry.text.try(&.text) || raise Crig::EncodeError.request("This API only currently supports text tool results")
              tool_result(
                tool_result.wire_call_id,
                output,
              )
            end
          end

          converted = other_contents.map { |content| InputItem.convert_user_content(content) }
          raise Crig::EncodeError.request("User message did not contain OpenAI Responses-compatible content") if converted.empty?
          [user(converted)]
        end

        private def self.from_core_assistant_message(message : Crig::Completion::Message) : Array(self)
          assistant_id = message.id || ""
          contents = message.content.to_a.compact_map(&.as?(Crig::Completion::AssistantContent))
          return [] of self if contents.empty?

          items = [] of self
          contents.each do |assistant_content|
            case assistant_content.kind
            in .text?
              text = assistant_content.text
              next unless text
              next if text.text.empty?
              content_type = AssistantContentType.text(AssistantContent.output_text(text.text))
              items << assistant([content_type], assistant_id)
            in .tool_call?
              tool_call = assistant_content.tool_call || raise Crig::EncodeError.request("Missing assistant tool call content")
              call_id, item_id = OpenAI.function_call_identity(tool_call)
              items << assistant([
                AssistantContentType.tool_call(
                  OutputFunctionCall.new(
                    tool_call.function.arguments,
                    call_id,
                    item_id,
                    tool_call.function.name
                  )
                ),
              ], assistant_id)
            in .reasoning?
              reasoning = assistant_content.reasoning || raise Crig::EncodeError.request("Missing assistant reasoning content")
              if openai_reasoning = OpenAIReasoning.from_core(reasoning)
                items << assistant([AssistantContentType.reasoning(openai_reasoning)], assistant_id)
              end
            in .image?
              raise Crig::EncodeError.request("Assistant image content is not supported in OpenAI Responses API")
            end
          end
          items
        end
      end

      struct InputContent
        enum Kind
          Message
          Reasoning
          FunctionCall
          FunctionCallOutput
          Compaction
        end

        getter kind : Kind
        getter message : Message?
        getter reasoning : OpenAIReasoning?
        getter function_call : OutputFunctionCall?
        getter function_call_output : ToolResult?
        getter compaction : JSON::Any?

        def initialize(
          @kind : Kind,
          @message : Message? = nil,
          @reasoning : OpenAIReasoning? = nil,
          @function_call : OutputFunctionCall? = nil,
          @function_call_output : ToolResult? = nil,
          @compaction : JSON::Any? = nil,
        )
        end

        def self.message(message : Message) : self
          new(Kind::Message, message: message)
        end

        def self.reasoning(reasoning : OpenAIReasoning) : self
          new(Kind::Reasoning, reasoning: reasoning)
        end

        def self.function_call(function_call : OutputFunctionCall) : self
          new(Kind::FunctionCall, function_call: function_call)
        end

        def self.function_call_output(function_call_output : ToolResult) : self
          new(Kind::FunctionCallOutput, function_call_output: function_call_output)
        end

        # An opaque compaction item, as returned by `/responses/compact` and
        # by a response whose context was compacted. Every field other than
        # `type` is preserved verbatim so a stateless client can replay the
        # compacted window (upstream #2269).
        def self.compaction(fields : JSON::Any) : self
          new(Kind::Compaction, compaction: fields)
        end

        def self.from_json_value(value : JSON::Any) : self
          case value["type"].as_s
          when "message"
            message(Message.from_json_value(value))
          when "reasoning"
            reasoning(OpenAIReasoning.from_json(value.to_json))
          when "function_call"
            function_call(OutputFunctionCall.from_json(value.to_json))
          when "function_call_output"
            function_call_output(ToolResult.from_json(value.to_json))
          when "compaction"
            fields = value.as_h?.try(&.dup) || {} of String => JSON::Any
            fields.delete("type")
            compaction(JSON.parse(fields.to_json))
          else
            raise Crig::ProviderError.response("Unsupported OpenAI input content type: #{value["type"].as_s}")
          end
        end

        def to_json_value : JSON::Any
          case @kind
          in .message?
            message = @message || raise Crig::EncodeError.request("Missing OpenAI message input content")
            message.to_json_value
          in .reasoning?
            reasoning = @reasoning || raise Crig::EncodeError.request("Missing OpenAI reasoning input content")
            reasoning.to_json_value
          in .function_call?
            function_call = @function_call || raise Crig::EncodeError.request("Missing OpenAI function call input content")
            function_call.to_json_value
          in .function_call_output?
            function_call_output = @function_call_output || raise Crig::EncodeError.request("Missing OpenAI function call output input content")
            function_call_output.to_json_value
          in .compaction?
            fields = (@compaction || JSON.parse("{}")).as_h?.try(&.dup) || {} of String => JSON::Any
            fields["type"] = JSON::Any.new("compaction")
            JSON.parse(fields.to_json)
          end
        end
      end

      struct InputItem
        getter role : Role?
        getter input : InputContent

        def initialize(@input : InputContent, @role : Role? = nil)
        end

        def self.system_message(content : String) : self
          new(InputContent.message(Message.system(content)), Role::System)
        end

        # The tool id slots this item carries: one for a function call's
        # `call_id`, one for a function-call output's (upstream
        # `message_with_tool_ids`'s slot walk).
        def tool_slot_count : Int32
          case input.kind
          in .function_call?, .function_call_output? then 1
          in .message?, .reasoning?, .compaction?    then 0
          end
        end

        # This item with its `call_id` replaced by the request's planned
        # spelling.
        def with_call_id(id : String) : self
          case input.kind
          in .function_call?
            if call = input.function_call
              return self.class.new(
                InputContent.function_call(
                  OutputFunctionCall.new(call.arguments, id, call.id, call.name, call.status),
                ),
                @role,
              )
            end
            self
          in .function_call_output?
            if output = input.function_call_output
              return self.class.new(
                InputContent.function_call_output(
                  ToolResult.new(id, output.output, output.status, output.output_content),
                ),
                @role,
              )
            end
            self
          in .message?, .reasoning?, .compaction?
            self
          end
        end

        # Assign one source message's planned ids across the items it converted
        # to, in source order (upstream `WireIds#apply`). Conversion may split
        # text into several items but keeps every call and output, so the
        # counts must agree.
        def self.assign_wire_tool_ids(
          items : Array(InputItem),
          spellings : Array(String),
          message_index : Int32,
        ) : Nil
          slots = items.sum(&.tool_slot_count)
          if slots != spellings.size
            raise Crig::Providers::Internal::WireSlotCount.new(message_index, spellings.size, slots)
          end

          offset = 0
          items.each_with_index do |item, index|
            next unless item.tool_slot_count == 1

            items[index] = item.with_call_id(spellings[offset])
            offset += 1
          end
        end

        def self.from_completion_message(message : Crig::Completion::Message) : Array(self)
          case message.role
          in .user?
            from_user_message(message)
          in .assistant?
            from_assistant_message(message)
          in .system?
            [system_message(message.rag_text || "")]
          end
        end

        def self.from_message(message : Message) : self
          case message.kind
          in .system?
            new(InputContent.message(message), Role::System)
          in .user?
            new(InputContent.message(message), Role::User)
          in .assistant?
            assistant_content = message.assistant_content || [] of AssistantContentType
            role = assistant_content.any?(&.kind.reasoning?) ? nil : Role::Assistant
            new(InputContent.message(message), role)
          in .assistant_input?
            new(InputContent.message(message), Role::Assistant)
          in .tool_result?
            new(
              InputContent.function_call_output(
                ToolResult.new(
                  (message.tool_call_id || raise Crig::EncodeError.request("Tool result `call_id` is required for OpenAI Responses API")),
                  message.output || raise Crig::EncodeError.request("Missing tool result output"),
                )
              )
            )
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          if value["type"].as_s == "tool"
            return from_message(Message.from_json_value(value))
          end

          if role = value["role"]?.try(&.as_s?)
            parsed_role = case role
                          when "system", "developer"
                            Role::System
                          when "user"
                            Role::User
                          when "assistant"
                            Role::Assistant
                          end
            new(
              InputContent.from_json_value(value),
              parsed_role
            )
          else
            new(InputContent.from_json_value(value))
          end
        end

        def to_json_value : JSON::Any
          if role = @role
            if message = @input.message
              if message.kind.assistant_input?
                return OpenAI.build_json_any do |json|
                  json.object do
                    json.field "type", "message"
                    json.field "role", role.to_wire
                    json.field "content", message.assistant_input || ""
                  end
                end
              end
            end

            value = @input.to_json_value.as_h
            unless value.has_key?("role")
              value = value.merge({"role" => JSON::Any.new(role.to_wire)})
            end
            JSON.parse(value.to_json)
          else
            @input.to_json_value
          end
        end

        private def self.from_user_message(message : Crig::Completion::Message) : Array(self)
          user_contents = message.content.to_a.compact_map(&.as?(Crig::Completion::UserContent))
          items = [] of self
          pending_user_content = [] of Crig::Completion::UserContent

          user_contents.each do |content|
            if content.kind.tool_result?
              unless pending_user_content.empty?
                converted = pending_user_content.map { |entry| convert_user_content(entry) }
                items << new(InputContent.message(Message.user(converted)), Role::User) unless converted.empty?
                pending_user_content = [] of Crig::Completion::UserContent
              end
              tool_result = content.tool_result || raise Crig::EncodeError.request("Missing tool result content")
              call_id = tool_result.wire_call_id
              blocks = tool_result.content.to_a
              if blocks.size == 1 && (single = blocks.first.text)
                items << new(InputContent.function_call_output(ToolResult.new(call_id, output: single.text)))
              else
                output_content = blocks.map { |entry| tool_result_content_to_output(entry) }
                items << new(InputContent.function_call_output(ToolResult.new(call_id, output_content: output_content)))
              end
            else
              pending_user_content << content
            end
          end

          unless pending_user_content.empty?
            converted = pending_user_content.map { |content| convert_user_content(content) }
            items << new(InputContent.message(Message.user(converted)), Role::User) unless converted.empty?
          end

          items
        end

        private def self.from_assistant_message(message : Crig::Completion::Message) : Array(self)
          assistant_id = message.id
          items = [] of self
          # Each message item's position, by id. Text blocks of one item join
          # it as more content parts, because duplicate input item ids are
          # rejected; blocks of distinct items keep their own item, id and
          # `phase` (upstream #2639).
          message_items = {} of String => Int32
          message.content.to_a.each do |content|
            assistant_content = content.as?(Crig::Completion::AssistantContent)
            next unless assistant_content

            case assistant_content.kind
            in .text?
              text = assistant_content.text
              next unless text
              wire_message = assistant_text_replay_message(assistant_id, text)
              next unless wire_message
              item_id = replay_message_item_id(wire_message)
              if item_id && (at = message_items[item_id]?)
                items[at] = append_replay_content(items[at], wire_message)
              else
                items << new(InputContent.message(wire_message), Role::Assistant)
                message_items[item_id] = items.size - 1 if item_id
              end
            in .tool_call?
              tool_call = assistant_content.tool_call || raise Crig::EncodeError.request("Missing assistant tool call content")
              call_id, item_id = OpenAI.function_call_identity(tool_call)
              items << new(
                InputContent.function_call(
                  OutputFunctionCall.new(
                    tool_call.function.arguments,
                    call_id,
                    item_id,
                    tool_call.function.name
                  )
                )
              )
            in .reasoning?
              reasoning = assistant_content.reasoning || raise Crig::EncodeError.request("Missing assistant reasoning content")
              if openai_reasoning = OpenAIReasoning.from_core(reasoning)
                items << new(InputContent.reasoning(openai_reasoning))
              end
            in .image?
              raise Crig::EncodeError.request("Assistant image content is not supported in OpenAI Responses API")
            end
          end
          items
        end

        # Builds the assistant input one text block replays as, using only
        # Responses-owned extras (upstream #2639). The item is the block's own
        # message item when its extras name one, and `id` otherwise; its
        # `phase` comes from the extras. Empty text is skipped unless the item
        # has an id and owned extras. Without an id the text replays id-less:
        # `phase` rides it, content-part extras do not.
        private def self.assistant_text_replay_message(assistant_id : String?, text : Crig::Completion::Text) : Message?
          own_extras = OpenAI.output_text_extras(text.additional_params)
          phase = own_extras.try { |extras| replay_message_field(extras, "phase") }
          item_id = own_extras.try { |extras| replay_message_field(extras, "message_id") } || assistant_id
          content_extras = own_extras.try do |extras|
            fields = extras.as_h? || {} of String => JSON::Any
            retained = fields.reject { |key, _| key == "phase" || key == "message_id" }
            retained.empty? ? nil : JSON.parse(retained.to_json)
          end

          return if text.text.empty? && !(own_extras && item_id)

          if id = item_id
            Message.assistant(
              [AssistantContentType.text(AssistantContent.output_text(text.text, content_extras))],
              id,
              phase: phase,
            )
          elsif phase
            # The id-less input message form has no `phase`; an output message
            # without its id carries one.
            Message.assistant(
              [AssistantContentType.text(AssistantContent.output_text(text.text))],
              "",
              phase: phase,
            )
          else
            Message.assistant_input(text.text)
          end
        end

        private def self.replay_message_field(extras : JSON::Any, key : String) : String?
          extras[key]?.try(&.as_s?).presence
        end

        private def self.replay_message_item_id(message : Message) : String?
          return unless message.kind.assistant?

          id = message.id
          id if id && !id.empty?
        end

        private def self.append_replay_content(item : InputItem, message : Message) : InputItem
          existing = item.input.message || return item
          more = message.assistant_content || [] of AssistantContentType
          combined = (existing.assistant_content || [] of AssistantContentType) + more
          merged = Message.new(
            Message::Kind::Assistant,
            assistant_content: combined,
            id: existing.id,
            name: existing.name,
            status: existing.status,
            phase: existing.phase,
          )
          new(InputContent.message(merged), Role::Assistant)
        end

        private def self.tool_result_content_to_output(entry : Crig::Completion::ToolResultContent) : JSON::Any
          if text = entry.text
            return input_text_output(text.text)
          end
          if value = entry.json_value
            return input_text_output(value.to_json)
          end

          image = entry.image || raise Crig::EncodeError.request("Unsupported tool result content type in Responses API")
          image_url = case image.data.kind
                      in .base64?
                        media_type = image.media_type.try { |image_media_type| Crig::Completion::MimeType.image_to_mime_type(image_media_type) } || ""
                        "data:#{media_type};base64,#{image.data.string_value}"
                      in .url?
                        image.data.string_value || ""
                      in .raw?, .string?, .file_id?, .unknown?
                        raise Crig::EncodeError.request("Unsupported tool result image source in Responses API")
                      end
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "input_image"
              json.field "image_url", image_url
              json.field "detail", image.detail.try(&.to_s.downcase) || "auto"
            end
          end
        end

        private def self.input_text_output(text : String) : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "input_text"
              json.field "text", text
            end
          end
        end

        def self.convert_user_content(content : Crig::Completion::UserContent) : UserContent
          case content.kind
          in .text?
            UserContent.text(content.text.try(&.text) || "")
          in .document?
            document = content.document || raise Crig::EncodeError.request("Missing document content")
            convert_document_content(document)
          in .image?
            image = content.image || raise Crig::EncodeError.request("Missing image content")
            convert_image_content(image)
          in .audio?
            audio = content.audio || raise Crig::EncodeError.request("Missing audio content")
            convert_audio_content(audio)
          in .tool_result?
            raise Crig::EncodeError.request("Tool results should be partitioned before content conversion")
          in .video?
            raise Crig::EncodeError.request("Unsupported message: #{content.kind}")
          end
        end

        private def self.convert_document_content(document : Crig::Completion::Document) : UserContent
          case document.data.kind
          in .base64?
            if document.media_type == Crig::Completion::DocumentMediaType::PDF
              UserContent.file(
                file_data: "data:application/pdf;base64,#{document.data.string_value || ""}",
                filename: "document.pdf"
              )
            else
              UserContent.text(document.data.string_value || "")
            end
          in .string?
            if document.media_type == Crig::Completion::DocumentMediaType::PDF
              UserContent.file(file_url: document.data.string_value || "", filename: "document.pdf")
            else
              UserContent.text(document.data.string_value || "")
            end
          in .url?
            if document.media_type.nil? || document.media_type == Crig::Completion::DocumentMediaType::PDF
              # A URL whose type the caller did not name: `input_file` fetches it
              # and reads the type itself (upstream #2632).
              UserContent.file(file_url: document.data.string_value || "")
            else
              raise Crig::EncodeError.request("Unsupported document type: #{document.data.kind}")
            end
          in .file_id?
            UserContent.file(file_id: document.data.string_value || "")
          in .raw?, .unknown?
            raise Crig::EncodeError.request("Raw file data not supported, encode as base64 first")
          end
        end

        private def self.convert_image_content(image : Crig::Completion::Image) : UserContent
          url = case image.data.kind
                in .base64?
                  media_type = image.media_type.try { |value| Crig::Completion::MimeType.image_to_mime_type(value) } || ""
                  "data:#{media_type};base64,#{image.data.string_value}"
                in .url?
                  image.data.string_value || ""
                in .raw?, .string?, .file_id?, .unknown?
                  raise Crig::EncodeError.request("Raw file data not supported, encode as base64 first")
                end

          UserContent.image(url, image.detail.try(&.to_s.downcase) || "auto")
        end

        private def self.convert_audio_content(audio : Crig::Completion::Audio) : UserContent
          case audio.data.kind
          in .base64?
            UserContent.audio(InputAudio.new(
              audio.data.string_value || "",
              Crig::Completion::MimeType.audio_to_mime_type(audio.media_type || Crig::Completion::AudioMediaType::MP3).sub("audio/", "")
            ))
          in .url?, .raw?, .file_id?, .string?, .unknown?
            raise Crig::EncodeError.request("Unsupported message: #{audio.data.kind}")
          end
        end
      end

      struct CompletionRequest
        getter input : Crig::OneOrMany(InputItem)
        getter model : String
        getter instructions : String?
        getter max_output_tokens : Int64?
        getter stream : Bool?
        getter temperature : Float64?
        getter tool_choice : JSON::Any?
        getter tools : Array(ResponsesToolDefinition)
        getter additional_parameters : AdditionalParameters

        def initialize(
          @input : Crig::OneOrMany(InputItem),
          @model : String,
          @instructions : String? = nil,
          @max_output_tokens : Int64? = nil,
          @stream : Bool? = nil,
          @temperature : Float64? = nil,
          @tool_choice : JSON::Any? = nil,
          @tools : Array(ResponsesToolDefinition) = [] of ResponsesToolDefinition,
          @additional_parameters : AdditionalParameters = AdditionalParameters.new,
        )
        end

        def with_structured_outputs(schema_name : String, schema : JSON::Any) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: @stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters.with_text(TextConfig.structured_output(schema_name, schema)),
          )
        end

        # The request a websocket turn writes (upstream's session rebuilds it from
        # its stored form): the socket is the stream, so `stream` is unstated, and
        # the parameters carry no background job. Everything else is kept.
        def for_websocket_turn(previous_response_id : String?) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: nil,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters.for_websocket_turn(previous_response_id),
          )
        end

        def with_reasoning(reasoning : Reasoning) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: @stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters.with_reasoning(reasoning),
          )
        end

        def with_tool(tool : ResponsesToolDefinition) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: @stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools + [tool],
            additional_parameters: @additional_parameters,
          )
        end

        def with_tools(tools : Enumerable(ResponsesToolDefinition)) : self
          tools.reduce(self) { |request, tool| request.with_tool(tool) }
        end

        def with_instructions(instructions : String?) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: instructions,
            max_output_tokens: @max_output_tokens,
            stream: @stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters,
          )
        end

        def with_temperature(temperature : Float64?) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: @stream,
            temperature: temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters,
          )
        end

        def with_max_output_tokens(max_output_tokens : Int64?) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: max_output_tokens,
            stream: @stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters,
          )
        end

        def with_additional_parameters(additional_parameters : AdditionalParameters) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: @stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: additional_parameters,
          )
        end

        def with_stream(stream : Bool) : self
          self.class.new(
            input: @input,
            model: @model,
            instructions: @instructions,
            max_output_tokens: @max_output_tokens,
            stream: stream,
            temperature: @temperature,
            tool_choice: @tool_choice,
            tools: @tools,
            additional_parameters: @additional_parameters,
          )
        end

        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "input" do
                json.array do
                  @input.each do |item|
                    item.to_json_value.to_json(json)
                  end
                end
              end
              json.field "model", @model
              if instructions = @instructions
                json.field "instructions", instructions
              end
              if max_output_tokens = @max_output_tokens
                json.field "max_output_tokens", max_output_tokens
              end
              if stream = @stream
                json.field "stream", stream
              end
              if temperature = @temperature
                json.field "temperature", temperature
              end
              if tool_choice = @tool_choice
                json.field "tool_choice" do
                  tool_choice.to_json(json)
                end
              end
              unless @tools.empty?
                json.field "tools" do
                  json.array do
                    @tools.each do |tool|
                      tool.to_json_value.to_json(json)
                    end
                  end
                end
              end
              @additional_parameters.to_json_value.as_h.each do |key, value|
                json.field key do
                  value.to_json(json)
                end
              end
            end
          end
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

        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("openai", @model, request.preamble, nil)

          payload = build_request(request)
          response = @client.post_json("/responses", payload.to_json_value.to_json)
          text = response.body

          if response.status_code >= 400
            raise Crig::ProviderError
              .from_http_response(response.status_code, text)
              .with_provider_request_id(response.headers["x-request-id"]?)
              .with_response_headers(response.headers)
          end

          body = CompletionResponsePayload.from_json(text)
          if error = body.error
            raise Crig::ProviderError.provider(error.message)
          end

          result = parse_completion_response(body)
          if response = result.raw_response
            span.record_response_metadata(response) if response.responds_to?(:get_response_id)
            span.record_token_usage(result.usage) if result.usage.responds_to?(:token_usage)
          end
          span.end_span
          result
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          payload = build_request(request).with_stream(true).to_json_value.as_h
          response = @client.post_json(
            "/responses",
            payload.to_json,
            {"Accept" => "text/event-stream"}
          )
          text = response.body

          if response.status_code >= 400
            raise Crig::ProviderError
              .from_http_response(response.status_code, text)
              .with_provider_request_id(response.headers["x-request-id"]?)
              .with_response_headers(response.headers)
          end

          raw_choices = parse_streaming_choices(text)
          Crig::StreamingCompletionResponse(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).stream_raw_choices(raw_choices)
        end

        # Fold an event-stream reply into the unary response it stands for: the
        # turn's content from its deltas and item events, and the terminal
        # `response.completed` object as the raw record (a gateway that always
        # streams states no reply document of its own).
        def completion_from_sse(
          text : String,
          provider : String = "openai",
          repair_envelopes : Bool = false,
        ) : Crig::Completion::CompletionResponse(JSON::Any)
          choices = parse_streaming_choices(text, repair_envelopes: repair_envelopes)
          terminal = choices.compact_map { |choice| choice.final_response.try(&.terminal) }.last?
          unless terminal
            # The reply stopped before the provider ended it: the same verdict
            # the driver reaches when a stream's frames run out (upstream
            # `ProviderError::Truncated`).
            raise Crig::ProviderError.truncated
          end

          streamed = Crig::StreamingCompletionResponse(
            Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
          ).from_raw_choices(choices)

          Crig::Completion::CompletionResponse(JSON::Any).new(
            streamed.choice.to_a,
            terminal.usage.try(&.to_crig_usage) || Crig::Completion::Usage.new,
            terminal.to_json_value,
            message_id: terminal.output.compact_map(&.message_id).first?,
            response_id: terminal.id,
            model: terminal.model.presence,
            finish_reason: OpenAI.finish_reason_for(terminal.status, terminal.incomplete_details),
            provider: provider,
          )
        end

        # The Responses request this model sends, before serialization. The
        # conversion is client-free and shared with the Responses wire.
        def create_completion_request(request : Crig::Completion::Request::CompletionRequest) : CompletionRequest
          ResponsesRequestBuilder.new(
            @model,
            @system_instructions_placement,
            @strict_tools,
          ).build(request)
        end

        # A request the model cannot build is reported as the request failure it
        # is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        # The Responses wire converts at its own dispatch boundary; this legacy
        # model (and the websocket session that reuses it) converts here.
        def build_request(request : Crig::Completion::Request::CompletionRequest) : CompletionRequest
          create_completion_request(request)
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        private def parse_completion_response(body : CompletionResponsePayload) : Crig::Completion::CompletionResponse(JSON::Any)
          body.to_completion_response
        end

        private def parse_usage(value : JSON::Any?) : Crig::Completion::Usage
          return Crig::Completion::Usage.new unless value
          ResponsesUsage.from_json(value.to_json).to_crig_usage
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
