require "json"
require "./chat"

module Crig
  module Providers
    module OpenAI
      # The fields only OpenAI's Responses route sends, each at the top level of
      # the body (upstream `providers/openai/extension/responses.rs`, v0.44
      # #2750), and the reply fields only a Responses reply carries.
      #
      # The enums upstream declares here already exist in this namespace for the
      # Responses wire, so the port reuses them instead of adding a second
      # spelling: `ReasoningSummary` is the port's `ReasoningSummaryLevel` (the
      # name `ReasoningSummary` is the reply's own summary item), `Truncation` is
      # `TruncationStrategy`, and `Include`/`ReasoningMode`/`ReasoningContext` are
      # the existing types, widened here by the members v0.44 added.
      struct OpenAiResponsesOptions
        # `reasoning.summary`, `.mode` and `.context`, merged beside the
        # `reasoning.effort` that a generation option sends.
        getter reasoning : ReasoningOptions?
        # `include`: extra output to return.
        getter include : Array(Include)
        # `conversation`: the id of a stored conversation the request joins.
        getter conversation : String?
        # `truncation`: what the provider does when the input outgrows the
        # context window.
        getter truncation : TruncationStrategy?
        # `context_management`: server-side compaction of the context.
        getter context_management : Array(ContextManagement)
        # `prompt_cache_options.comparison_response_id`, merged beside the `ttl`
        # and `mode` that a cache generation option sends.
        getter prompt_cache_options : PromptCacheOptions?
        # `background`: run the response asynchronously.
        getter background : Bool?
        # `max_tool_calls`: the most built-in tool calls the response makes.
        getter max_tool_calls : Int32?
        # `top_logprobs`: 0 to 20 most likely tokens per position.
        getter top_logprobs : Int32?
        # `access_programs`: the access programs the request runs under.
        getter access_programs : AccessPrograms?

        def initialize(
          @reasoning : ReasoningOptions? = nil,
          @include : Array(Include) = [] of Include,
          @conversation : String? = nil,
          @truncation : TruncationStrategy? = nil,
          @context_management : Array(ContextManagement) = [] of ContextManagement,
          @prompt_cache_options : PromptCacheOptions? = nil,
          @background : Bool? = nil,
          @max_tool_calls : Int32? = nil,
          @top_logprobs : Int32? = nil,
          @access_programs : AccessPrograms? = nil,
        )
        end

        # Send `reasoning.summary`.
        def reasoning_summary(summary : ReasoningSummaryLevel) : self
          copy(reasoning: (@reasoning || ReasoningOptions.new).summary(summary))
        end

        # Send `reasoning.mode`.
        def reasoning_mode(mode : ReasoningMode) : self
          copy(reasoning: (@reasoning || ReasoningOptions.new).mode(mode))
        end

        # Send `reasoning.context`.
        def reasoning_context(context : ReasoningContext) : self
          copy(reasoning: (@reasoning || ReasoningOptions.new).context(context))
        end

        # Add `include` entries.
        def include(entries : Array(Include)) : self
          copy(entries: @include + entries)
        end

        # Send `conversation`.
        def conversation(id : String) : self
          copy(conversation: id)
        end

        # Send `truncation`.
        def truncation(truncation : TruncationStrategy) : self
          copy(truncation: truncation)
        end

        # Add `context_management` entries.
        def context_management(entries : Array(ContextManagement)) : self
          copy(context_management: @context_management + entries)
        end

        # Send `prompt_cache_options.comparison_response_id`.
        def prompt_cache_comparison(response_id : String) : self
          copy(prompt_cache_options: PromptCacheOptions.new(response_id))
        end

        # Send `background`.
        def background(background : Bool) : self
          copy(background: background)
        end

        # Send `max_tool_calls`.
        def max_tool_calls(max : Int32) : self
          copy(max_tool_calls: max)
        end

        # Send `top_logprobs`.
        def top_logprobs(count : Int32) : self
          copy(top_logprobs: count)
        end

        # Send `access_programs`.
        def access_programs(programs : AccessPrograms) : self
          copy(access_programs: programs)
        end

        # The object the body carries under the Responses section, with the
        # unset options left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if options = @reasoning
                json.field "reasoning", options.to_json_value
              end
              unless @include.empty?
                json.field "include" do
                  json.array { @include.each { |entry| json.string(entry.to_wire) } }
                end
              end
              if value = @conversation
                json.field "conversation", value
              end
              if value = @truncation
                json.field "truncation", value.to_wire
              end
              unless @context_management.empty?
                json.field "context_management" do
                  json.array { @context_management.each(&.to_json_value.to_json(json)) }
                end
              end
              if options = @prompt_cache_options
                json.field "prompt_cache_options", options.to_json_value
              end
              # `false` is a set option ("do not run asynchronously"), so it is
              # written; only an unset one is left out.
              if runs = @background
                json.field "background", runs
              elsif @background == false
                json.field "background", false
              end
              if value = @max_tool_calls
                json.field "max_tool_calls", value
              end
              if value = @top_logprobs
                json.field "top_logprobs", value
              end
              if programs = @access_programs
                json.field "access_programs", programs.to_json_value
              end
            end
          end
        end

        # Whether the section writes no field.
        def empty? : Bool
          @reasoning.nil? && @include.empty? && @conversation.nil? && @truncation.nil? &&
            @context_management.empty? && @prompt_cache_options.nil? && @background.nil? &&
            @max_tool_calls.nil? && @top_logprobs.nil? && @access_programs.nil?
        end

        private def copy(
          reasoning : ReasoningOptions? = @reasoning,
          entries : Array(Include) = @include,
          conversation : String? = @conversation,
          truncation : TruncationStrategy? = @truncation,
          context_management : Array(ContextManagement) = @context_management,
          prompt_cache_options : PromptCacheOptions? = @prompt_cache_options,
          background : Bool? = @background,
          max_tool_calls : Int32? = @max_tool_calls,
          top_logprobs : Int32? = @top_logprobs,
          access_programs : AccessPrograms? = @access_programs,
        ) : self
          self.class.new(
            reasoning, entries, conversation, truncation, context_management,
            prompt_cache_options, background, max_tool_calls, top_logprobs, access_programs,
          )
        end
      end

      # The `reasoning` fields beside its effort.
      struct ReasoningOptions
        # `reasoning.summary`.
        getter summary : ReasoningSummaryLevel?
        # `reasoning.mode`.
        getter mode : ReasoningMode?
        # `reasoning.context`.
        getter context : ReasoningContext?

        def initialize(
          @summary : ReasoningSummaryLevel? = nil,
          @mode : ReasoningMode? = nil,
          @context : ReasoningContext? = nil,
        )
        end

        # Send `reasoning.summary`.
        def summary(summary : ReasoningSummaryLevel) : self
          self.class.new(summary, @mode, @context)
        end

        # Send `reasoning.mode`.
        def mode(mode : ReasoningMode) : self
          self.class.new(@summary, mode, @context)
        end

        # Send `reasoning.context`.
        def context(context : ReasoningContext) : self
          self.class.new(@summary, @mode, context)
        end

        # The object the body carries under `reasoning`, with the unset fields
        # left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if value = @summary
                json.field "summary", value.to_wire
              end
              if value = @mode
                json.field "mode", value.to_wire
              end
              if value = @context
                json.field "context", value.to_wire
              end
            end
          end
        end
      end

      # One `context_management` entry: compaction of the context once it
      # reaches `compact_threshold` tokens, or at the provider's threshold.
      # Upstream's tagged enum holds this one variant.
      struct ContextManagement
        # The token count compaction starts at; nil for the provider's.
        getter compact_threshold : Int32?

        def initialize(@compact_threshold : Int32? = nil)
        end

        # Compaction at `threshold` tokens, or at the provider's threshold.
        def self.compaction(threshold : Int32? = nil) : self
          new(threshold)
        end

        # `{"type": "compaction"}` with the threshold when one is set.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "compaction"
              if value = @compact_threshold
                json.field "compact_threshold", value
              end
            end
          end
        end
      end

      # The `prompt_cache_options` fields a cache generation option does not
      # send.
      struct PromptCacheOptions
        # An earlier response whose cache use this one is compared with.
        getter comparison_response_id : String?

        def initialize(@comparison_response_id : String? = nil)
        end

        # The object the body carries, with the unset field left out.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object do
              if value = @comparison_response_id
                json.field "comparison_response_id", value
              end
            end
          end
        end
      end

      # The access programs a request runs under.
      struct AccessPrograms
        # `cyber`: the cyber-security access program.
        getter cyber : CyberAccess

        def initialize(@cyber : CyberAccess)
        end

        # The `cyber` program at `access`.
        def self.cyber(access : CyberAccess) : self
          new(access)
        end

        # `{"cyber": ...}`.
        def to_json_value : JSON::Any
          OpenAI.build_json_any do |json|
            json.object { json.field "cyber", @cyber.to_wire }
          end
        end
      end

      # The cyber-security access program's level.
      enum CyberAccess
        # `standard`.
        Standard
        # `daybreak_blue`.
        DaybreakBlue
        # `daybreak_red`.
        DaybreakRed

        # The snake-case word OpenAI reads.
        def to_wire : String
          case self
          in .standard?      then "standard"
          in .daybreak_blue? then "daybreak_blue"
          in .daybreak_red?  then "daybreak_red"
          end
        end
      end

      # The `phase` of one `message` item of a Responses reply.
      struct ItemPhase
        include JSON::Serializable

        # The item's `id`.
        getter id : String
        # The item's `phase`, such as `final_answer`, when it names one.
        getter phase : String? = nil

        def initialize(@id : String, @phase : String? = nil)
        end
      end

      # The fields a Responses reply's envelope carries, as OpenAI's extras read
      # them. Upstream keeps this view `pub(crate)` inside the extension because
      # ChatGPT's extras read it too; the port has no crate privacy, so it is a
      # plain type here and the ChatGPT extension (a later slice) shares it by
      # name.
      struct Envelope
        getter service_tier : String?
        getter reasoning_effort : String?
        getter reasoning_summary : String?
        getter reasoning_mode : String?
        getter reasoning_context : String?
        getter prompt_cache_retention : String?
        getter incomplete_reason : String?
        getter phases : Array(ItemPhase)?

        def initialize(
          @service_tier : String? = nil,
          @reasoning_effort : String? = nil,
          @reasoning_summary : String? = nil,
          @reasoning_mode : String? = nil,
          @reasoning_context : String? = nil,
          @prompt_cache_retention : String? = nil,
          @incomplete_reason : String? = nil,
          @phases : Array(ItemPhase)? = nil,
        )
        end

        # The envelope of `raw`. A `reasoning` that is not an object, as a
        # compatible server's text reasoning, gives no reasoning fields.
        def self.from_reply(raw : JSON::Any) : self
          reasoning = raw.as_h?.try(&.["reasoning"]?).try(&.as_h?)
          phases = message_phases(raw)
          new(
            service_tier: Crig::Completion::Options.reply_text(raw, "/service_tier"),
            reasoning_effort: reasoning_fields(reasoning, "effort"),
            reasoning_summary: reasoning_fields(reasoning, "summary"),
            reasoning_mode: reasoning_fields(reasoning, "mode"),
            reasoning_context: reasoning_fields(reasoning, "context"),
            prompt_cache_retention: Crig::Completion::Options.reply_text(raw, "/prompt_cache_retention"),
            incomplete_reason: Crig::Completion::Options.reply_text(raw, "/incomplete_details/reason"),
            phases: phases,
          )
        end

        private def self.reasoning_fields(reasoning : Hash(String, JSON::Any)?, key : String) : String?
          return unless field = reasoning.try(&.[key]?)

          field.as_s? || raise JSON::ParseException.new("reasoning.#{key} is a string", 0, 0)
        end

        # The `phase` of each `message` item in `/output`, in order; nil when the
        # output holds no message.
        private def self.message_phases(raw : JSON::Any) : Array(ItemPhase)?
          output = raw.as_h?.try(&.["output"]?).try(&.as_a?)
          return unless output

          messages = output.compact_map do |item|
            fields = item.as_h?
            next unless fields.try(&.["type"]?).try(&.as_s?) == "message"

            ItemPhase.from_json(item.to_json)
          end
          messages.empty? ? nil : messages
        end
      end
    end
  end
end
