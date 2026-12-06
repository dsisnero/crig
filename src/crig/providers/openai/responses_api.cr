require "../../operation/priced"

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
          when "web_search_call.results"
            Include::WebSearchCallResults
          when "web_search_call.action.sources"
            Include::WebSearchCallActionSources
          when "message.input_image.image_url"
            Include::MessageInputImageImageUrl
          when "computer_call_output.output.image_url"
            Include::ComputerCallOutputOutputImageUrl
          when "reasoning.encrypted_content"
            Include::ReasoningEncryptedContent
          when "code_interpreter_call.outputs"
            Include::CodeInterpreterCallOutputs
          when "message.output_text.logprobs"
            Include::MessageOutputTextLogprobs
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
          getter cached_tokens : UInt64
          # Input tokens written to the prompt cache, part of `input_tokens`;
          # absent when the model reports no cache writes (upstream #2631).
          @[JSON::Field(key: "cache_write_tokens")]
          getter cache_write_tokens : UInt64? = nil

          def initialize(@cached_tokens : UInt64 = 0_u64, @cache_write_tokens : UInt64? = nil)
          end

          def +(other : self) : self
            writes = if (lhs = @cache_write_tokens) && (rhs = other.cache_write_tokens)
                       Crig::Completion::Usage.saturated(lhs, rhs)
                     else
                       @cache_write_tokens || other.cache_write_tokens
                     end
            self.class.new(Crig::Completion::Usage.saturated(@cached_tokens, other.cached_tokens), writes)
          end
        end

        struct OutputTokensDetails
          include JSON::Serializable

          @[JSON::Field(key: "reasoning_tokens")]
          getter reasoning_tokens : UInt64

          def initialize(@reasoning_tokens : UInt64 = 0_u64)
          end

          def +(other : self) : self
            self.class.new(Crig::Completion::Usage.saturated(@reasoning_tokens, other.reasoning_tokens))
          end
        end

        @[JSON::Field(key: "input_tokens")]
        getter input_tokens : UInt64
        @[JSON::Field(key: "input_tokens_details")]
        getter input_tokens_details : InputTokensDetails?
        @[JSON::Field(key: "output_tokens")]
        getter output_tokens : UInt64
        @[JSON::Field(key: "output_tokens_details")]
        getter output_tokens_details : OutputTokensDetails?
        @[JSON::Field(key: "total_tokens")]
        getter total_tokens : UInt64

        def initialize(
          @input_tokens : UInt64 = 0_u64,
          @input_tokens_details : InputTokensDetails? = nil,
          @output_tokens : UInt64 = 0_u64,
          @output_tokens_details : OutputTokensDetails? = nil,
          @total_tokens : UInt64 = 0_u64,
        )
        end

        def to_crig_usage : Crig::Completion::Usage
          Crig::Completion::Usage.new(
            input_tokens: @input_tokens,
            output_tokens: @output_tokens,
            total_tokens: @total_tokens,
            cached_input_tokens: @input_tokens_details.try(&.cached_tokens) || 0_u64,
            cache_creation_input_tokens: @input_tokens_details.try(&.cache_write_tokens) || 0_u64,
            reasoning_tokens: @output_tokens_details.try(&.reasoning_tokens) || 0_u64,
          )
        end

        def +(other : self) : self
          self.class.new(
            input_tokens: Crig::Completion::Usage.saturated(@input_tokens, other.input_tokens),
            input_tokens_details: add_optional_details(@input_tokens_details, other.input_tokens_details),
            output_tokens: Crig::Completion::Usage.saturated(@output_tokens, other.output_tokens),
            output_tokens_details: add_optional_details(@output_tokens_details, other.output_tokens_details),
            total_tokens: Crig::Completion::Usage.saturated(@total_tokens, other.total_tokens),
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

        # The pinned canonical block: the item's summaries and visible text are
        # its reasoning text, and the provider item itself is kept verbatim so
        # its ciphertext, signatures and id replay unchanged.
        def to_completion_content : Crig::Completion::AssistantContent
          text = (@summary.map(&.text) + @content.map(&.text))
            .map(&.strip)
            .reject(&.empty?)
            .join("\n\n")
          block = Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Reasoning,
            reasoning: Crig::Completion::Reasoning.new(text, redacted: text.empty?),
          )
          block.with_native(native_item)
        end

        # This item in the wire's own shape, `type` included.
        private def native_item : JSON::Any
          fields = JSON.parse(to_json).as_h
          fields["type"] = JSON::Any.new("reasoning")
          JSON::Any.new(fields)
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

            [Crig::Completion::AssistantContent.tool_call(function_call.call_id,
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
            block = Crig::Completion::AssistantContent.text(@text)
            if extras = @extras
              item = {"type" => JSON::Any.new("output_text"), "text" => JSON::Any.new(@text)}
              extras.as_h?.try(&.each { |key, value| item[key] = value })
              block = block.with_native(JSON::Any.new(item))
            end
            block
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
