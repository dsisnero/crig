require "json"
require "http/headers"

module Crig
  module Completion
    class PromptError < Exception
      enum Kind
        # A provider operation failed (upstream `PromptError::CompletionError`,
        # which now carries the unified `ProviderError`).
        CompletionError
        # A failure that crossed a wire as its report (upstream
        # `PromptError::Report`): the report is the message, and its provider
        # facts are read through this error.
        Report
        MemoryError
        ToolError
        ToolServerError
        MaxTurnsError
        PromptCancelled
        UnknownToolCall
        Other
      end

      getter kind : Kind
      getter chat_history : Array(Message)?
      getter prompt : Message?
      getter max_turns : Int32?
      getter reason : String?
      getter completion_error : ProviderError?
      # The report a relayed failure delivered (upstream `PromptError::Report`).
      getter report : ErrorReport?
      getter memory_error : Crig::Memory::MemoryError?
      getter tool_error : Crig::ToolSetError?
      getter tool_server_error : Crig::ToolServerError?
      getter tool_name : String?
      getter available_tools : Array(String)?
      getter allowed_tools : Array(String)?

      def initialize(
        message : String,
        @kind : Kind = Kind::Other,
        @chat_history : Array(Message)? = nil,
        @prompt : Message? = nil,
        @max_turns : Int32? = nil,
        @reason : String? = nil,
        @completion_error : ProviderError? = nil,
        @report : ErrorReport? = nil,
        @memory_error : Crig::Memory::MemoryError? = nil,
        @tool_error : Crig::ToolSetError? = nil,
        @tool_server_error : Crig::ToolServerError? = nil,
        @tool_name : String? = nil,
        @available_tools : Array(String)? = nil,
        @allowed_tools : Array(String)? = nil,
      )
        super(message)
      end

      def self.completion_error(error : ProviderError) : self
        new("CompletionError: #{error.message}", Kind::CompletionError, completion_error: error)
      end

      # A failure reported over the wire (upstream `PromptError::Report`): the
      # report's message is this error's, unprefixed.
      def self.report(report : ErrorReport, chat_history : Array(Message)? = nil) : self
        new(report.message, Kind::Report, chat_history: chat_history, report: report)
      end

      def self.memory_error(error : Crig::Memory::MemoryError) : self
        new("MemoryError: #{error.message}", Kind::MemoryError, memory_error: error)
      end

      def self.tool_error(error : Crig::ToolSetError) : self
        new("ToolCallError: #{error.message}", Kind::ToolError, tool_error: error)
      end

      def self.tool_server_error(error : Crig::ToolServerError) : self
        new("ToolServerError: #{error.message}", Kind::ToolServerError, tool_server_error: error)
      end

      def self.prompt_cancelled(chat_history : Array(Message), reason : String) : self
        new("PromptCancelled: #{reason}", Kind::PromptCancelled, chat_history: chat_history, reason: reason)
      end

      def self.max_turns_exceeded(max_turns : Int32, chat_history : Array(Message), prompt : Message) : self
        reason = "MaxTurnsExceeded: #{max_turns}"
        new(
          reason,
          Kind::MaxTurnsError,
          chat_history: chat_history,
          prompt: prompt,
          max_turns: max_turns,
          reason: reason,
        )
      end

      def self.unknown_tool_call(
        tool_name : String,
        available_tools : Array(String),
        allowed_tools : Array(String),
        chat_history : Array(Message),
      ) : self
        msg = "UnknownToolCall: #{tool_name} (available: #{available_tools.join(", ")}, allowed: #{allowed_tools.join(", ")})"
        new(
          msg,
          Kind::UnknownToolCall,
          chat_history: chat_history,
          tool_name: tool_name,
          available_tools: available_tools,
          allowed_tools: allowed_tools,
        )
      end

      # A complete tool call whose arguments were not JSON (upstream #2447:
      # `PromptError::Report` carrying a response report). The message names the
      # call and what the parser rejected; the report stays a plain response
      # failure, as upstream's `malformed_tool_input_report` builds it.
      def self.malformed_tool_input(
        tool_name : String,
        error : String,
        chat_history : Array(Message)? = nil,
      ) : self
        report(
          ErrorReport.new(
            ErrorKind::Response,
            "tool call `#{tool_name}` arrived with malformed JSON input: #{error}",
          ),
          chat_history,
        )
      end

      include ProviderResponseHelpers

      # The preserved reply's body, from a wrapped completion error or a
      # delivered report.
      def provider_response_body : String?
        @completion_error.try(&.provider_response_body) || @report.try(&.provider_response_body)
      end

      # The preserved reply's HTTP status, from either carrier.
      def provider_response_status : Int32?
        @completion_error.try(&.provider_response_status) || @report.try(&.provider_response_status)
      end

      # The provider's transport request id, from either carrier.
      def provider_request_id : String?
        @completion_error.try(&.provider_request_id) || @report.try(&.provider_request_id)
      end

      # The preserved reply's headers, from either carrier.
      def provider_response_headers : HTTP::Headers?
        @completion_error.try(&.provider_response_headers) || @report.try(&.provider_response_headers)
      end
    end

    class StructuredOutputError < Exception
      enum Kind
        PromptError
        DeserializationError
        EmptyResponse
        Other
      end

      getter kind : Kind
      getter prompt_error : PromptError?
      getter source_error : Exception?

      def initialize(
        message : String,
        @kind : Kind = Kind::Other,
        @prompt_error : PromptError? = nil,
        @source_error : Exception? = nil,
      )
        super(message)
      end

      def self.prompt_error(error : PromptError) : self
        new("PromptError: #{error.message}", Kind::PromptError, prompt_error: error, source_error: error)
      end

      def self.deserialization_error(error : Exception) : self
        new("DeserializationError: #{error.message || error.class.name}", Kind::DeserializationError, source_error: error)
      end

      def self.empty_response : self
        new("EmptyResponse: model returned no content", Kind::EmptyResponse)
      end
    end

    module GetTokenUsage
      abstract def token_usage : Usage?
    end

    module Prompt
      abstract def prompt(prompt : Message | String) : String
    end

    module Chat
      abstract def chat(prompt : Message | String, chat_history : Array(Message)) : String
    end

    module TypedPrompt
      abstract def prompt_typed(type : T.class, prompt : Message | String) forall T
    end

    module Completion
      abstract def completion(prompt : Message | String, chat_history : Array(Message)) : Request::CompletionRequestBuilder
    end

    module CompletionModel
      abstract def completion(request : Request::CompletionRequest)
      abstract def stream(request : Request::CompletionRequest)
      abstract def completion_request(prompt : Message | String) : Request::CompletionRequestBuilder

      def completion_async(request : Request::CompletionRequest)
        Crig::Concurrency.run do
          completion(request)
        end
      end

      def stream_async(request : Request::CompletionRequest)
        Crig::Concurrency.run do
          stream(request)
        end
      end

      # Whether the model supports native structured output alongside tool calls.
      # OpenAI Chat Completions defers response_format while tools are present
      # and no tool result exists yet, then applies it once tools have run.
      # Override to true for providers where native output composes with tools.
      def composes_native_output_with_tools? : Bool
        false
      end

      # Whether the model answers a forced tool choice (`Required` or
      # `Specific`) with an error. Rig then does not force the output tool of
      # its own structured-output flow (upstream #2632).
      def rejects_forced_tool_choice? : Bool
        false
      end
    end

    module CompletionModelDyn
      abstract def completion(request : Request::CompletionRequest)
      abstract def stream(request : Request::CompletionRequest)
      abstract def completion_request(prompt : Message) : Request::CompletionRequestBuilder

      def completion_async(request : Request::CompletionRequest)
        Crig::Concurrency.run do
          completion(request)
        end
      end

      def stream_async(request : Request::CompletionRequest)
        Crig::Concurrency.run do
          stream(request)
        end
      end

      def composes_native_output_with_tools? : Bool
        false
      end

      # Whether the model answers a forced tool choice with an error
      # (upstream #2632).
      def rejects_forced_tool_choice? : Bool
        false
      end
    end

    struct ToolDefinition
      include JSON::Serializable

      getter name : ToolName
      getter description : String
      getter parameters : JSON::Any

      # A tool the model may call by `name` (upstream
      # `ToolDefinition::new(ToolName, …)`): a definition with no name is a tool
      # the model can never call, so the name is a `ToolName` and an empty one is
      # refused when the definition is built *and* when a stored document loads.
      def initialize(name : String | ToolName, @description : String, @parameters : JSON::Any)
        @name = ToolName.from(name)
      end
    end

    # The normalized ending of a generation.
    struct FinishReason
      # Upstream marks this enum `#[non_exhaustive]` (#2735) so a release may
      # grow it. Crystal cannot hold that attribute, but it needs no refusal arm
      # either: an exhaustive `case … in` over an enum fails to compile when a
      # member is added, and the compiler rejects an `else` on such a case. The
      # guard is the two exhaustive cases below (`#to_wire` and `#to_json`) plus
      # `spec/crig/completion/non_exhaustive_guard_spec.cr`, which walks the
      # members and their spellings.
      enum Kind
        Stop
        Length
        ToolCalls
        ContentFilter
        Other
      end

      getter kind : Kind
      getter other : String?

      def initialize(@kind : Kind, @other : String? = nil)
      end

      def self.from_wire(value : String) : self
        case value
        when "stop", "end_turn" then new(Kind::Stop)
          # Context-window exhaustion and output-budget exhaustion both truncate.
        when "length", "max_tokens", "model_length" then new(Kind::Length)
        when "tool_calls", "function_call"          then new(Kind::ToolCalls)
        when "content_filter"                       then new(Kind::ContentFilter)
        else                                             new(Kind::Other, value)
        end
      end

      def to_wire : String
        case @kind
        in .stop?           then "stop"
        in .length?         then "length"
        in .tool_calls?     then "tool_calls"
        in .content_filter? then "content_filter"
        in .other?          then @other || "other"
        end
      end

      # Provider-neutral signal that generation was cut short. Keep unknown
      # provider spellings distinct from this policy decision.
      def truncated_output? : Bool
        @kind.length? || @kind.content_filter?
      end

      # The diagnostic an answerless turn states, naming the remedy a known
      # truncation reason has and staying generic otherwise (upstream
      # `FinishReason::no_answer_message`).
      def no_answer_message : String
        remedy = if @kind.length?
                   "the turn ran out of output budget before producing one — raise max_tokens for this request"
                 elsif @kind.content_filter?
                   "the provider filtered the response — the content, not the budget, is what it objected to"
                 else
                   "the turn ended before producing one"
                 end
        "the model produced no answer and stopped with finish_reason=#{@kind}; #{remedy}"
      end

      def to_json(json : JSON::Builder) : Nil
        case @kind
        in .other?
          # A provider spelling outside the normalized vocabulary is carried
          # verbatim, nested under `other` (upstream's `Other(String)` variant).
          json.object { json.field "other", @other || "other" }
        in .stop?           then json.string("stop")
        in .length?         then json.string("length")
        in .tool_calls?     then json.string("tool_calls")
        in .content_filter? then json.string("content_filter")
        end
      end

      # The wire spelling, strictly: a normalized name or `{"other": ...}`. A
      # provider's own spelling (`end_turn`, `max_tokens`, …) is what `from_wire`
      # maps, not what a response carries.
      def self.new(pull : JSON::PullParser) : self
        if pull.kind.begin_object?
          value = JSON::Any.new(pull).as_h
          other = value["other"]?.try(&.as_s?)
          raise "A finish reason object carries its `other` label" if other.nil?

          new(Kind::Other, other)
        else
          case spelling = pull.read_string
          when "stop"           then new(Kind::Stop)
          when "length"         then new(Kind::Length)
          when "tool_calls"     then new(Kind::ToolCalls)
          when "content_filter" then new(Kind::ContentFilter)
          else
            raise JSON::ParseException.new("Unknown finish reason: #{spelling.inspect}", 0, 0)
          end
        end
      end
    end

    def self.allowed_tool_names_for_choice(executable_tool_names : Enumerable(String), tool_choice : ToolChoice?) : Set(String)
      case tool_choice
      when nil
        Set.new(executable_tool_names)
      when .none?
        Set(String).new
      when .auto?, .required?
        Set.new(executable_tool_names)
      when .specific?
        names = tool_choice.function_names
        Set.new(names)
      else
        Set(String).new
      end
    end

    # The text and summaries of one reasoning part, concatenated in order
    # (upstream `completion::request::reasoning_text`): encrypted and redacted
    # reasoning carries no text. Distinct from `Reasoning#display_text`, which
    # is the port's newline-joined display form and keeps redacted data; that
    # one feeds telemetry, this one is what a caller's `#reasoning` reads.
    def self.reasoning_text(reasoning : Reasoning?) : String
      return "" unless reasoning

      reasoning.content.compact_map do |content|
        case content.kind
        in .text?                  then content.text
        in .summary?               then content.summary
        in .encrypted?, .redacted? then nil
        end
      end.join
    end

    # Whether a turn delivered an answer: real text, a tool call or an image
    # is one; reasoning alone is scratch work (upstream
    # `message::turn_delivered_no_answer`).
    def self.turn_delivered_no_answer(choice : Enumerable(AssistantContent)) : Bool
      choice.none? do |content|
        case content.kind
        when .text?
          text = content.text
          !(text.nil? || text.text.empty?)
        when .tool_call?, .image?
          true
        else
          false
        end
      end
    end

    def self.validate_tool_call_name?(
      tool_name : String,
      executable_tool_names : Enumerable(String),
      allowed_tool_names : Enumerable(String),
      chat_history : Array(Message),
    ) : PromptError?
      return if allowed_tool_names.includes?(tool_name)

      PromptError.unknown_tool_call(
        tool_name,
        executable_tool_names.to_a,
        allowed_tool_names.to_a,
        chat_history,
      )
    end
  end
end

require "./completion/cost"
require "./completion/usage"
require "./completion/model_ref"
require "./completion/tool_name"
require "./completion/options/effort"
require "./completion/options/cache_retention"
require "./completion/options/service_tier"
require "./completion/options/verbosity"
require "./completion/options/on_unsupported"
require "./completion/options/reasoning"
require "./completion/options/unsupported_option"
require "./completion/options/option_fields"
require "./completion/options/mapping"
require "./completion/options/option_map"
require "./completion/options/mapper"
require "./completion/options/raw_at"
require "./completion/options/base_input"
require "./completion/options/merge"
require "./completion/options/options_error"
require "./completion/options/extension_options"
require "./completion/options/provider_options"
require "./completion/options/reply_extras"
require "./completion/options/provider_extension"
require "./completion/options/final_body"
require "./completion/options/generation_options"
require "./completion/completion_response"
require "./completion/wire_response_metadata"
require "./completion/provider_capabilities"
require "./completion/message"
require "./completion/message_helpers"
require "./completion/issuer"
require "./completion/native/api"
require "./completion/native/origin"
require "./completion/native/fingerprint"
require "./completion/native/native"
require "./completion/native/opaque"
require "./completion/sealed_reasoning"
require "./completion/request"
require "./completion/cache_rates"
require "./completion/cache_cost"
