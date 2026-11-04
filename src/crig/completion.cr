require "json"
require "http/headers"

module Crig
  module Completion
    class CompletionError < Exception
      enum Kind
        HttpError
        JsonError
        UrlError
        RequestError
        ResponseError
        ProviderError
        ProviderResponse
        CacheExpired
        Other
      end

      getter kind : Kind
      getter source_error : Exception?
      getter provider_response : ProviderResponseError?
      # The handle a `CacheExpired` failure named (upstream #2379).
      getter cache_name : String?

      def initialize(
        message : String,
        @kind : Kind = Kind::Other,
        @source_error : Exception? = nil,
        @provider_response : ProviderResponseError? = nil,
        @cache_name : String? = nil,
      )
        super(message)
      end

      def self.http_error(error : Exception) : self
        new("HttpError: #{error.message || error.class.name}", Kind::HttpError, error)
      end

      def self.json_error(error : Exception) : self
        new("JsonError: #{error.message || error.class.name}", Kind::JsonError, error)
      end

      def self.url_error(error : Exception) : self
        new("UrlError: #{error.message || error.class.name}", Kind::UrlError, error)
      end

      def self.request_error(error : Exception) : self
        new("RequestError: #{error.message || error.class.name}", Kind::RequestError, error)
      end

      # A request rejected at the send boundary (upstream `ProviderError::Request`).
      def self.invalid_request(message : String) : self
        new("RequestError: #{message}", Kind::RequestError)
      end

      def self.response_error(message : String) : self
        new("ResponseError: #{message}", Kind::ResponseError)
      end

      def self.provider_error(message : String) : self
        new("ProviderError: #{message}", Kind::ProviderError)
      end

      def self.from_http_response(status : Int32, body : String, headers : HTTP::Headers? = nil) : self
        pr = ProviderResponseError.new(status: status, body: body, headers: headers)
        if 200 <= status && status < 300
          new("ProviderResponseError: #{pr}", Kind::ProviderResponse, provider_response: pr)
        else
          new("HttpError: Invalid status code #{status} #{ProviderResponseError.status_description(status)} with message: #{body}", Kind::HttpError, provider_response: pr)
        end
      end

      # Transport paths that captured a provider request ID preserve a
      # non-success response as ProviderResponse so the status, body, ID, and
      # headers have one durable home.
      def self.from_http_response_with_request_id(
        status : Int32,
        body : String,
        provider_request_id : String?,
      ) : self
        pr = ProviderResponseError.new(status: status, body: body)
          .with_provider_request_id(provider_request_id)
        new("ProviderResponseError: #{pr}", Kind::ProviderResponse, provider_response: pr)
      end

      def self.from_provider_body(body : String) : self
        pr = ProviderResponseError.without_status(body)
        new("ProviderResponseError: #{pr}", Kind::ProviderResponse, provider_response: pr)
      end

      # A non-success HTTP reply preserved as the provider response, so the
      # status, body, and headers survive (upstream #2379).
      def self.from_provider_response(status : Int32, body : String, headers : HTTP::Headers? = nil) : self
        pr = ProviderResponseError.new(status: status, body: body, headers: headers)
        new("ProviderResponseError: #{pr}", Kind::ProviderResponse, provider_response: pr)
      end

      # A request for an existing context-cache handle answered 403 or 404
      # (upstream #2379). The reply is kept, since it can name a cause other
      # than expiry.
      def self.cache_expired(name : String, response : ProviderResponseError) : self
        new(
          "cached content `#{name}` is expired or was deleted: #{response.body}",
          Kind::CacheExpired,
          provider_response: response,
          cache_name: name,
        )
      end

      def with_response_headers(headers : HTTP::Headers?) : self
        return self unless response = @provider_response

        captured = response.with_headers(headers)
        return self if captured.same?(response)

        CompletionError.new(message || "", @kind, @source_error, captured, @cache_name)
      end

      include Crig::ProviderResponseHelpers

      def provider_response_body : String?
        if @kind.http_error? || @kind.provider_response? || @kind.cache_expired?
          @provider_response.try(&.body)
        end
      end

      def provider_response_status : Int32?
        if @kind.http_error? || @kind.provider_response? || @kind.cache_expired?
          @provider_response.try(&.status)
        end
      end

      def provider_response_headers : HTTP::Headers?
        if @kind.http_error? || @kind.provider_response? || @kind.cache_expired?
          @provider_response.try(&.headers)
        end
      end

      def provider_request_id : String?
        if @kind.http_error? || @kind.provider_response? || @kind.cache_expired?
          @provider_response.try(&.provider_request_id)
        end
      end

      # Whether the provider response's retry verdict is positive (upstream
      # #2500, #2582): a refusal is never retryable, a non-success status is
      # classified by `retryable_status`, and otherwise the transport's
      # `transient` verdict decides. False when no provider response carried a
      # verdict.
      def retryable? : Bool
        @provider_response.try(&.retryable?) == true
      end

      # Whether this is the provider's final verdict on the content.
      def refusal? : Bool
        @provider_response.try(&.refusal) == true
      end
    end

    class PromptError < Exception
      enum Kind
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
      getter completion_error : CompletionError?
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
        @completion_error : CompletionError? = nil,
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

      def self.completion_error(error : CompletionError) : self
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

      getter name : String
      getter description : String
      getter parameters : JSON::Any

      def initialize(@name : String, @description : String, @parameters : JSON::Any)
      end
    end

    # A provider's reported token counters (upstream `Usage`). Every counter is
    # optional: a counter the provider did not send is `nil`, distinct from a
    # reported zero. Reproduced semantics: `total_tokens == input_tokens +
    # output_tokens` unless absent, and summing never turns a reported counter
    # into an unreported one.
    struct Usage
      include JSON::Serializable
      include GetTokenUsage

      getter input_tokens : Int64?
      getter output_tokens : Int64?
      getter total_tokens : Int64?
      getter cached_input_tokens : Int64?
      getter cache_creation_input_tokens : Int64?
      getter reasoning_tokens : Int64?
      getter tool_use_prompt_tokens : Int64?

      def initialize(
        @input_tokens : Int64? = nil,
        @output_tokens : Int64? = nil,
        @total_tokens : Int64? = nil,
        @cached_input_tokens : Int64? = nil,
        @cache_creation_input_tokens : Int64? = nil,
        @reasoning_tokens : Int64? = nil,
        @tool_use_prompt_tokens : Int64? = nil,
      )
      end

      def self.new(pull : JSON::PullParser)
        input_tokens = nil
        output_tokens = nil
        total_tokens = nil
        cached_input_tokens = nil
        cache_creation = nil
        reasoning = nil
        tool_use_prompt_tokens = nil

        pull.read_object do |key|
          case key
          when "input_tokens"                then input_tokens = pull.read_int.to_i64
          when "output_tokens"               then output_tokens = pull.read_int.to_i64
          when "total_tokens"                then total_tokens = pull.read_int.to_i64
          when "cached_input_tokens"         then cached_input_tokens = pull.read_int.to_i64
          when "cache_creation_input_tokens" then cache_creation = pull.read_int.to_i64
          when "reasoning_tokens"            then reasoning = pull.read_int.to_i64
          when "tool_use_prompt_tokens"      then tool_use_prompt_tokens = pull.read_int.to_i64
          else                                    pull.skip
          end
        end

        new(
          input_tokens: input_tokens,
          output_tokens: output_tokens,
          total_tokens: total_tokens,
          cached_input_tokens: cached_input_tokens,
          cache_creation_input_tokens: cache_creation,
          reasoning_tokens: reasoning,
          tool_use_prompt_tokens: tool_use_prompt_tokens,
        )
      end

      def token_usage : Usage?
        self
      end

      # Whether the provider reported any counter at all, reported zeros
      # included (upstream `Usage::is_reported`).
      # ameba:disable Naming/PredicateName
      def is_reported? : Bool
        !(@input_tokens.nil? &&
          @output_tokens.nil? &&
          @total_tokens.nil? &&
          @cached_input_tokens.nil? &&
          @cache_creation_input_tokens.nil? &&
          @reasoning_tokens.nil? &&
          @tool_use_prompt_tokens.nil?)
      end

      # Backward-compatible alias for `#is_reported?`.
      def has_values? : Bool
        is_reported?
      end

      def +(other : self) : self
        self.class.new(
          input_tokens: Usage.add_counter(@input_tokens, other.input_tokens),
          output_tokens: Usage.add_counter(@output_tokens, other.output_tokens),
          total_tokens: Usage.add_counter(@total_tokens, other.total_tokens),
          cached_input_tokens: Usage.add_counter(@cached_input_tokens, other.cached_input_tokens),
          cache_creation_input_tokens: Usage.add_counter(@cache_creation_input_tokens, other.cache_creation_input_tokens),
          reasoning_tokens: Usage.add_counter(@reasoning_tokens, other.reasoning_tokens),
          tool_use_prompt_tokens: Usage.add_counter(@tool_use_prompt_tokens, other.tool_use_prompt_tokens),
        )
      end

      def add!(other : self) : self
        @input_tokens = Usage.add_counter(@input_tokens, other.input_tokens)
        @output_tokens = Usage.add_counter(@output_tokens, other.output_tokens)
        @total_tokens = Usage.add_counter(@total_tokens, other.total_tokens)
        @cached_input_tokens = Usage.add_counter(@cached_input_tokens, other.cached_input_tokens)
        @cache_creation_input_tokens = Usage.add_counter(@cache_creation_input_tokens, other.cache_creation_input_tokens)
        @reasoning_tokens = Usage.add_counter(@reasoning_tokens, other.reasoning_tokens)
        @tool_use_prompt_tokens = Usage.add_counter(@tool_use_prompt_tokens, other.tool_use_prompt_tokens)
        self
      end

      # Sum two counters where an unreported side does not turn a reported one
      # into "unreported" (upstream `add_counter`).
      def self.add_counter(lhs : Int64?, rhs : Int64?) : Int64?
        return if lhs.nil? && rhs.nil?

        (lhs || 0_i64) + (rhs || 0_i64)
      end

      # Report each counter that the provider sent; an absent counter is
      # omitted (upstream `skip_serializing_if = "Option::is_none"`).
      def to_json(json : JSON::Builder) : Nil
        json.object do
          write_counter(json, "input_tokens", @input_tokens)
          write_counter(json, "output_tokens", @output_tokens)
          write_counter(json, "total_tokens", @total_tokens)
          write_counter(json, "cached_input_tokens", @cached_input_tokens)
          write_counter(json, "cache_creation_input_tokens", @cache_creation_input_tokens)
          write_counter(json, "reasoning_tokens", @reasoning_tokens)
          write_counter(json, "tool_use_prompt_tokens", @tool_use_prompt_tokens)
        end
      end

      private def write_counter(json : JSON::Builder, key : String, value : Int64?) : Nil
        json.field(key, value) if value
      end
    end

    struct FinishReason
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
        json.string(to_wire)
      end

      def self.new(pull : JSON::PullParser) : self
        from_wire(pull.read_string)
      end
    end

    struct ResponseIdentity
      getter message_id : String?
      getter response_id : String?
      getter provider_request_id : String?

      def initialize(@message_id : String? = nil, @response_id : String? = nil, @provider_request_id : String? = nil)
      end
    end

    # Provider-neutral metadata retained when an agent erases a concrete model.
    struct ResponseMetadata
      getter provider : String
      getter raw : JSON::Any
      getter identity : ResponseIdentity
      getter usage : Usage
      getter model : String?
      getter finish_reason : FinishReason?
      getter headers : HTTP::Headers?
      getter raw_body : String?

      def initialize(
        @provider : String,
        @raw : JSON::Any,
        @identity : ResponseIdentity = ResponseIdentity.new,
        @usage : Usage = Usage.new,
        @model : String? = nil,
        @finish_reason : FinishReason? = nil,
        @headers : HTTP::Headers? = nil,
        @raw_body : String? = nil,
      )
      end
    end

    struct CompletionResponse(T)
      getter choice : Array(AssistantContent)
      getter usage : Usage
      getter raw_response : T
      getter message_id : String?
      getter response_id : String?
      getter provider_request_id : String?
      getter provider : String
      getter model : String?
      getter finish_reason : FinishReason?
      getter response_headers : HTTP::Headers?
      getter raw_body : String?
      getter normalized_raw : JSON::Any?

      def initialize(
        @choice : Array(AssistantContent),
        @usage : Usage,
        @raw_response : T,
        @message_id : String? = nil,
        @response_id : String? = nil,
        @model : String? = nil,
        @finish_reason : FinishReason? = nil,
        @provider_request_id : String? = nil,
        @provider : String = "unknown",
        @response_headers : HTTP::Headers? = nil,
        @raw_body : String? = nil,
        @normalized_raw : JSON::Any? = nil,
      )
        if @finish_reason.try(&.kind.stop?) && @choice.any?(&.kind.tool_call?)
          @finish_reason = FinishReason.new(FinishReason::Kind::ToolCalls)
        end
      end

      # Compatibility constructor for provider adapters that have not yet
      # migrated from the old non-empty wrapper.
      def initialize(
        choice : Crig::OneOrMany(AssistantContent),
        usage : Usage,
        raw_response : T,
        message_id : String? = nil,
        response_id : String? = nil,
        model : String? = nil,
        finish_reason : FinishReason? = nil,
        provider_request_id : String? = nil,
        provider : String = "unknown",
        response_headers : HTTP::Headers? = nil,
        raw_body : String? = nil,
        normalized_raw : JSON::Any? = nil,
      )
        initialize(choice.to_a, usage, raw_response, message_id, response_id, model, finish_reason, provider_request_id, provider, response_headers, raw_body, normalized_raw)
      end

      def identity : ResponseIdentity
        ResponseIdentity.new(@message_id, @response_id, @provider_request_id)
      end

      def metadata : ResponseMetadata
        raw = @normalized_raw || begin
          case response = @raw_response
          when JSON::Any then response
          else                JSON::Any.new(response.to_s)
          end
        end
        ResponseMetadata.new(@provider, raw, identity, @usage, @model, @finish_reason, @response_headers, @raw_body)
      end

      def with_transport_metadata(headers : HTTP::Headers, raw_body : String, normalized_raw : JSON::Any? = nil) : self
        request_id = headers["x-request-id"]? || headers["request-id"]? || @provider_request_id
        self.class.new(
          @choice,
          @usage,
          @raw_response,
          @message_id,
          @response_id,
          @model,
          @finish_reason,
          request_id,
          @provider,
          headers,
          raw_body,
          normalized_raw || @normalized_raw,
        )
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

require "./completion/model_ref"
require "./completion/wire_response_metadata"
require "./completion/provider_capabilities"
require "./completion/message"
require "./completion/issuer"
require "./completion/sealed_reasoning"
require "./completion/request"
require "./completion/cache_rates"
require "./completion/cache_cost"
