require "json"
require "./catalog_error"
require "./model_spec"
require "./modalities"
require "./reasoning_support"
require "./cache_support"
require "./pricing"
require "./sampling"
require "./compat"
require "../completion/options/effort"
require "../completion/options/cache_retention"

module Crig
  module Catalog
    # One model's row as models.dev spells it, plus the facts rig adds under
    # `rig`, and how a row becomes a `ModelSpec` (upstream `catalog::row::Row`).
    # Every field is optional, so an override row names only what it changes;
    # fields rig does not read are ignored — except inside `rig`, whose `Strict`
    # decoding makes an unknown key an error, as upstream's `deny_unknown_fields`
    # does, so a misspelt fact is never silently dropped.
    struct Row
      include JSON::Serializable

      # A row's `limit` object: the most tokens it reads and writes in one
      # request. models.dev writes `0` for "none", which `#spec` drops.
      struct Limits
        include JSON::Serializable

        getter context : Int64? = nil
        getter output : Int64? = nil

        def initialize(@context : Int64? = nil, @output : Int64? = nil)
        end
      end

      # A row's `cost` object: USD per million tokens. models.dev writes a whole
      # price as an integer, which `Float64` reads.
      struct Prices
        include JSON::Serializable

        getter input : Float64? = nil
        getter output : Float64? = nil
        getter cache_read : Float64? = nil
        getter cache_write : Float64? = nil

        def initialize(
          @input : Float64? = nil,
          @output : Float64? = nil,
          @cache_read : Float64? = nil,
          @cache_write : Float64? = nil,
        )
        end
      end

      # A row's `modalities` object. Only `input` is read: the catalog lists no
      # output modality other than text.
      struct ModalityList
        include JSON::Serializable

        getter input : Array(String) = [] of String

        def initialize(@input : Array(String) = [] of String)
        end
      end

      # One entry of `reasoning_options`: `effort` with its `values`,
      # `budget_tokens` with its `min` and `max`, or `toggle`.
      struct ReasoningOption
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter kind : String
        getter values : Array(String) = [] of String
        getter min : Int32? = nil
        getter max : Int32? = nil
      end

      # The facts models.dev does not carry, entered by hand under `rig`. A
      # field is nil when the row leaves it out, so an explicit `false` is
      # distinguishable from "not stated" when an override is laid on.
      #
      # `Strict`, as upstream's `deny_unknown_fields` makes this object alone:
      # the row around it ignores what rig does not read, while a misspelt fact
      # here is an error rather than a silently absent fact.
      struct Facts
        include JSON::Serializable
        include JSON::Serializable::Strict

        getter reasoning_default : Completion::Options::Effort? = nil
        getter cache : Array(Completion::Options::CacheRetention)? = nil
        getter sampling : Sampling? = nil
        getter reasoning_field : String? = nil
        getter adaptive_thinking : Bool? = nil
        getter thinking_off : String? = nil
        getter mid_conversation_system : Bool? = nil
        getter rejects_forced_tool_choice : Bool? = nil
        getter binds_context : Bool? = nil
        getter prompt_cache_options : Bool? = nil
        getter chat_tools_need_reasoning_off : Bool? = nil

        def initialize(
          @reasoning_default : Completion::Options::Effort? = nil,
          @cache : Array(Completion::Options::CacheRetention)? = nil,
          @sampling : Sampling? = nil,
          @reasoning_field : String? = nil,
          @adaptive_thinking : Bool? = nil,
          @thinking_off : String? = nil,
          @mid_conversation_system : Bool? = nil,
          @rejects_forced_tool_choice : Bool? = nil,
          @binds_context : Bool? = nil,
          @prompt_cache_options : Bool? = nil,
          @chat_tools_need_reasoning_off : Bool? = nil,
        )
        end

        # `self` with every fact `over` states put on top.
        def overlay(over : self) : self
          self.class.new(
            reasoning_default: over.reasoning_default || @reasoning_default,
            cache: over.cache || @cache,
            sampling: over.sampling || @sampling,
            reasoning_field: over.reasoning_field || @reasoning_field,
            adaptive_thinking: pick(over.adaptive_thinking, @adaptive_thinking),
            thinking_off: over.thinking_off || @thinking_off,
            mid_conversation_system: pick(over.mid_conversation_system, @mid_conversation_system),
            rejects_forced_tool_choice: pick(over.rejects_forced_tool_choice, @rejects_forced_tool_choice),
            binds_context: pick(over.binds_context, @binds_context),
            prompt_cache_options: pick(over.prompt_cache_options, @prompt_cache_options),
            chat_tools_need_reasoning_off: pick(over.chat_tools_need_reasoning_off, @chat_tools_need_reasoning_off),
          )
        end

        # The same facts as the encoder-facing `Compat`.
        def compat : Compat
          Compat.new(
            reasoning_field: @reasoning_field,
            adaptive_thinking: @adaptive_thinking || false,
            thinking_off: @thinking_off,
            mid_conversation_system: @mid_conversation_system || false,
            rejects_forced_tool_choice: @rejects_forced_tool_choice || false,
            binds_context: @binds_context || false,
            prompt_cache_options: @prompt_cache_options || false,
            chat_tools_need_reasoning_off: @chat_tools_need_reasoning_off || false,
          )
        end

        # `over`'s fact when it states one, else `base`. An explicit `false` is
        # a statement, which is why `||` is not enough.
        private def pick(over : T, base : T) : T forall T
          over.nil? ? base : over
        end
      end

      getter name : String? = nil
      getter reasoning : Bool? = nil
      # The reasoning options the row lists, or nil when it lists none.
      getter reasoning_options : Array(ReasoningOption)? = nil
      getter tool_call : Bool? = nil
      getter structured_output : Bool? = nil
      getter temperature : Bool? = nil
      # The input modalities the row lists, or nil when it lists none.
      getter modalities : ModalityList? = nil
      getter limit : Limits = Limits.new
      getter cost : Prices = Prices.new
      getter status : String? = nil
      getter rig : Facts = Facts.new

      def initialize(
        @name : String? = nil,
        @reasoning : Bool? = nil,
        @reasoning_options : Array(ReasoningOption)? = nil,
        @tool_call : Bool? = nil,
        @structured_output : Bool? = nil,
        @temperature : Bool? = nil,
        @modalities : ModalityList? = nil,
        @limit : Limits = Limits.new,
        @cost : Prices = Prices.new,
        @status : String? = nil,
        @rig : Facts = Facts.new,
      )
      end

      # A row decoded from a parsed value, as `Catalog.from_json` reads each
      # model of a section.
      def self.from_value(value : JSON::Any) : self
        new(JSON::PullParser.new(value.to_json))
      end

      # `self` with every field `over` states put on top. `limit`, `cost` and
      # `rig` merge field by field; any other field `over` states replaces.
      def overlay(over : self) : self
        self.class.new(
          name: over.name || @name,
          reasoning: pick(over.reasoning, @reasoning),
          reasoning_options: over.reasoning_options || @reasoning_options,
          tool_call: pick(over.tool_call, @tool_call),
          structured_output: pick(over.structured_output, @structured_output),
          temperature: pick(over.temperature, @temperature),
          modalities: over.modalities || @modalities,
          limit: Limits.new(
            context: over.limit.context || @limit.context,
            output: over.limit.output || @limit.output,
          ),
          cost: Prices.new(
            input: over.cost.input || @cost.input,
            output: over.cost.output || @cost.output,
            cache_read: over.cost.cache_read || @cost.cache_read,
            cache_write: over.cost.cache_write || @cost.cache_write,
          ),
          status: over.status || @status,
          rig: @rig.overlay(over.rig),
        )
      end

      # The spec of model `id` served by `provider`.
      def spec(provider : Providers::Registry::ProviderId, id : String) : ModelSpec
        max_output_tokens = positive(@limit.output)
        ModelSpec.new(
          id: id,
          provider: provider,
          display_name: @name || id,
          context_window: positive(@limit.context),
          max_output_tokens: max_output_tokens,
          input: input_modalities,
          reasoning: reasoning_support(max_output_tokens),
          caching: CacheSupport.new(@rig.cache || [] of Completion::Options::CacheRetention),
          tools: @tool_call || false,
          structured_output: @structured_output || false,
          pricing: priced,
          deprecated: @status == "deprecated",
          sampling: @rig.sampling || (@temperature ? Sampling::Any : nil),
          compat: @rig.compat,
        )
      end

      private def input_modalities : Modalities
        text = false
        image = false
        audio = false
        video = false
        pdf = false
        (@modalities.try(&.input) || [] of String).each do |modality|
          case modality
          when "text"  then text = true
          when "image" then image = true
          when "audio" then audio = true
          when "video" then video = true
          when "pdf"   then pdf = true
          end
        end
        Modalities.new(text: text, image: image, audio: audio, video: video, pdf: pdf)
      end

      # The reasoning `reasoning_options` describes: effort `values` but `none`
      # (and any word that is no effort level, such as Groq's `default`), a
      # `none` value or a `toggle` entry for turning it off, and
      # `budget_tokens`, whose absent `max` is the output limit.
      private def reasoning_support(max_output_tokens : Int32?) : ReasoningSupport
        supported = @reasoning || false
        options = @reasoning_options || [] of ReasoningOption
        levels, can_disable = reasoning_levels(options)
        ReasoningSupport.new(
          supported: supported,
          levels: supported ? levels : [] of Completion::Options::Effort,
          budget: supported ? reasoning_budget(options, max_output_tokens) : nil,
          can_disable: supported && can_disable,
          default: supported ? @rig.reasoning_default : nil,
        )
      end

      # The effort levels the options list, and whether one of them (or a
      # `toggle` entry) turns reasoning off.
      private def reasoning_levels(options : Array(ReasoningOption)) : {Array(Completion::Options::Effort), Bool}
        levels = [] of Completion::Options::Effort
        can_disable = false
        options.each do |option|
          case option.kind
          when "effort"
            option.values.each do |value|
              if level = effort(value)
                levels << level unless levels.includes?(level)
              elsif value == "none"
                can_disable = true
              end
            end
          when "toggle"
            can_disable = true
          end
        end
        {levels, can_disable}
      end

      # The budget the last `budget_tokens` entry describes; its absent `max` is
      # the output limit.
      private def reasoning_budget(options : Array(ReasoningOption), max_output_tokens : Int32?) : Range(Int32, Int32)?
        option = options.reverse.find { |candidate| candidate.kind == "budget_tokens" }
        return unless option

        (option.min || 0)..(option.max || max_output_tokens || Int32::MAX)
      end

      private def priced : Pricing?
        input = @cost.input
        output = @cost.output
        return unless input && output

        Pricing.new(
          input: input,
          output: output,
          cache_read: @cost.cache_read,
          cache_write: @cost.cache_write,
        )
      end

      # The effort level `word` names, or nil for a word that names none (such
      # as Groq's `default`, or `none`, which turns reasoning off instead).
      private def effort(word : String) : Completion::Options::Effort?
        case word
        when "minimal" then Completion::Options::Effort::Minimal
        when "low"     then Completion::Options::Effort::Low
        when "medium"  then Completion::Options::Effort::Medium
        when "high"    then Completion::Options::Effort::High
        when "xhigh"   then Completion::Options::Effort::XHigh
        when "max"     then Completion::Options::Effort::Max
        end
      end

      # A limit models.dev records, unless it is `0` (its spelling of "none") or
      # does not fit an `Int32`.
      private def positive(limit : Int64?) : Int32?
        return unless limit
        return unless limit > 0
        return unless limit <= Int32::MAX

        limit.to_i32
      end

      # `over`'s value when it states one, else `base`.
      private def pick(over : T, base : T) : T forall T
        over.nil? ? base : over
      end
    end
  end
end
