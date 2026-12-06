module Crig
  struct InvalidToolCallContext
    getter tool_name : String
    getter tool_call_id : String?
    getter internal_call_id : String?
    getter args : String?
    getter available_tools : Array(String)
    getter allowed_tools : Array(String)
    getter tool_choice : Crig::Completion::ToolChoice?
    getter chat_history : Array(Crig::Completion::Message)
    getter? is_streaming : Bool
    # Why the call was rejected: an unknown name, or arguments that were not
    # JSON (upstream `InvalidToolCallContext::reason`, #2447).
    getter reason : InvalidToolCallReason

    def initialize(
      tool_name : String | Crig::Completion::ToolName,
      @available_tools : Array(String),
      @allowed_tools : Array(String),
      @chat_history : Array(Crig::Completion::Message),
      @tool_call_id : String? = nil,
      @internal_call_id : String? = nil,
      @args : String? = nil,
      @tool_choice : Crig::Completion::ToolChoice? = nil,
      @is_streaming : Bool = false,
      @reason : InvalidToolCallReason = InvalidToolCallReason.unknown_tool,
    )
      @tool_name = tool_name.to_s
    end
  end

  struct InvalidToolCallHookAction
    enum Kind
      Fail
      Retry
      Repair
      Skip
      Stop
    end

    getter kind : Kind
    getter feedback : String?
    getter reason : String?
    getter tool_name : String?

    def initialize(@kind : Kind, @feedback : String? = nil, @reason : String? = nil, @tool_name : String? = nil)
    end

    def self.fail : self
      new(Kind::Fail)
    end

    def self.retry(feedback : String) : self
      new(Kind::Retry, feedback: feedback)
    end

    def self.repair(tool_name : String) : self
      new(Kind::Repair, tool_name: tool_name)
    end

    def self.skip(reason : String) : self
      new(Kind::Skip, reason: reason)
    end

    # Cancel the run with `reason` instead of recovering or failing the call
    # (upstream `InvalidToolCallAction::Stop`).
    def self.stop(reason : String) : self
      new(Kind::Stop, reason: reason)
    end
  end

  module PromptType
  end

  struct Standard
    include PromptType
  end

  struct Extended
    include PromptType
  end

  struct CompletionCall
    include JSON::Serializable

    getter call_index : Int32
    getter usage : Crig::Completion::Usage?
    getter response_id : String?
    getter provider_request_id : String?
    getter finish_reason : Crig::Completion::FinishReason?
    getter raw : JSON::Any

    def initialize(
      @call_index : Int32,
      @usage : Crig::Completion::Usage?,
      @response_id : String? = nil,
      @provider_request_id : String? = nil,
      @finish_reason : Crig::Completion::FinishReason? = nil,
      @raw : JSON::Any = JSON::Any.new(nil),
    )
    end

    def self.from_response(call_index : Int32, metadata : Crig::Completion::ResponseMetadata) : self
      identity = metadata.identity
      new(
        call_index,
        metadata.usage,
        identity.response_id,
        identity.provider_request_id,
        metadata.finish_reason,
        metadata.raw,
      )
    end
  end

  struct PromptResponse
    getter output : String
    getter usage : Crig::Completion::Usage
    getter messages : Array(Crig::Completion::Message)?
    getter completion_calls : Array(CompletionCall)
    getter content : Crig::OneOrMany(Crig::Completion::AssistantContent)
    getter response_metadata : Crig::Completion::ResponseMetadata?

    def initialize(
      @output : String,
      @usage : Crig::Completion::Usage,
      @messages : Array(Crig::Completion::Message)? = nil,
      @completion_calls : Array(CompletionCall) = [] of CompletionCall,
      @content : Crig::OneOrMany(Crig::Completion::AssistantContent) = Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text("")),
      @response_metadata : Crig::Completion::ResponseMetadata? = nil,
    )
    end

    def with_messages(messages : Array(Crig::Completion::Message)) : self
      self.class.new(@output, @usage, messages, @completion_calls, @content, @response_metadata)
    end

    def with_completion_calls(calls : Array(CompletionCall)) : self
      self.class.new(@output, @usage, @messages, calls, @content, @response_metadata)
    end

    def with_content(content : Crig::OneOrMany(Crig::Completion::AssistantContent)) : self
      self.class.new(@output, @usage, @messages, @completion_calls, content, @response_metadata)
    end

    def with_response_metadata(metadata : Crig::Completion::ResponseMetadata) : self
      self.class.new(@output, @usage, @messages, @completion_calls, @content, metadata)
    end

    def self.empty : self
      new("", Crig::Completion::Usage.new)
    end

    # The response's wire form (upstream `PromptResponse`'s serde derive):
    # the aggregated usage, the run's completion calls, its transcript and its
    # structured content. `output` is derived from the content's text parts, as
    # the pin derives it; the port's `response_metadata` is runner bookkeeping
    # and stays off the wire.
    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "usage" do
          @usage.to_json(json)
        end
        json.field "completion_calls" do
          json.array { @completion_calls.each(&.to_json(json)) }
        end
        json.field "messages" do
          json.array { (@messages || [] of Crig::Completion::Message).each(&.to_json(json)) }
        end
        json.field "content" do
          json.array { @content.to_a.each(&.to_json(json)) }
        end
      end
    end

    def self.new(pull : JSON::PullParser) : self
      usage = nil.as(Crig::Completion::Usage?)
      completion_calls = [] of CompletionCall
      messages = nil.as(Array(Crig::Completion::Message)?)
      content = [] of Crig::Completion::AssistantContent
      pull.read_object do |key|
        case key
        when "usage"
          usage = Crig::Completion::Usage.new(pull)
        when "completion_calls"
          pull.read_array { completion_calls << CompletionCall.new(pull) }
        when "messages"
          messages ||= [] of Crig::Completion::Message
          pull.read_array { (messages ||= [] of Crig::Completion::Message) << Crig::Completion::Message.new(pull) }
        when "content"
          pull.read_array { content << Crig::Completion::AssistantContent.new(pull) }
        else
          pull.skip
        end
      end
      output = content.compact_map { |part| part.text.try(&.text) }.join
      new(output, usage || Crig::Completion::Usage.new, messages,
        completion_calls,
        Crig::OneOrMany(Crig::Completion::AssistantContent).many(content))
    end

    def self.from_json(string : String) : self
      new(JSON::PullParser.new(string))
    end

    def to_s(io : IO) : Nil
      io << @output
    end
  end

  struct TypedPromptResponse(T)
    include JSON::Serializable

    getter output : T
    getter usage : Crig::Completion::Usage
    getter completion_calls : Array(CompletionCall)

    def initialize(
      @output : T,
      @usage : Crig::Completion::Usage,
      @completion_calls : Array(CompletionCall) = [] of CompletionCall,
    )
    end

    def with_completion_calls(calls : Array(CompletionCall)) : self
      self.class.new(@output, @usage, calls)
    end
  end

  struct PromptRequest(S, M)
    getter agent : Crig::Agent(M)
    getter prompt : Crig::Completion::Message
    getter runner : AgentRunner(M)
    getter memory : Crig::Memory::ConversationMemory?
    getter conversation_id : String?

    def initialize(
      @agent : Crig::Agent(M),
      @prompt : Crig::Completion::Message,
      @runner : AgentRunner(M),
      @memory : Crig::Memory::ConversationMemory? = nil,
      @conversation_id : String? = nil,
    )
    end

    # -- Backward-compatible getters that delegate to the runner --

    def chat_history : Array(Crig::Completion::Message)?
      @runner.chat_history
    end

    def max_turns : Int32
      @runner.max_turns
    end

    def concurrency : Int32
      @runner.concurrency
    end

    # -- Construction --

    def self.from_agent(agent : Crig::Agent(M), prompt : Crig::Completion::Message | String) : self
      prompt_message = prompt.is_a?(String) ? Crig::Completion::Message.user(prompt) : prompt
      runner = agent.runner(prompt_message)
        .max_turns(agent.default_max_turns || 1)
      new(agent, prompt_message, runner, memory: agent.memory, conversation_id: agent.default_conversation_id)
    end

    def extended_details : PromptRequest(Crig::Extended, M)
      PromptRequest(Crig::Extended, M).new(@agent, @prompt, @runner, @memory, @conversation_id)
    end

    # -- Builder setters (mutate the runner in place) --

    def max_turns(depth : Int) : self
      @runner.max_turns(depth.to_i32)
      self
    end

    def preamble(preamble : String) : self
      @runner.preamble(preamble)
      self
    end

    def without_preamble : self
      @runner.without_preamble
      self
    end

    def temperature(temperature : Float64) : self
      @runner.temperature(temperature)
      self
    end

    def without_temperature : self
      @runner.without_temperature
      self
    end

    def max_tokens(max_tokens : Int) : self
      @runner.max_tokens(max_tokens.to_u64)
      self
    end

    def without_max_tokens : self
      @runner.without_max_tokens
      self
    end

    def tool_choice(tool_choice : Completion::ToolChoice) : self
      @runner.tool_choice(tool_choice)
      self
    end

    def without_tool_choice : self
      @runner.without_tool_choice
      self
    end

    def tool_context(context : Tool::ToolContext) : self
      @runner.tool_context(context)
      self
    end

    def additional_params(params : JSON::Any) : self
      @runner.additional_params(params)
      self
    end

    def without_additional_params : self
      @runner.without_additional_params
      self
    end

    def with_tool_concurrency(concurrency : Int) : self
      @runner.tool_concurrency(concurrency.to_i32)
      self
    end

    def with_history(history : Array(Crig::Completion::Message)) : self
      @runner.chat_history(history.dup)
      self
    end

    def with_hook(hook : AgentHook) : self
      @runner.add_hook(hook)
      self
    end

    # Supplies this request's default runtime model without mutating the
    # agent. Model-selection hooks can still replace it for each attempt.
    def using_model(model : M) : self
      @runner.using_model(model)
      self
    end

    def conversation(id : String) : self
      self.class.new(@agent, @prompt, @runner, @memory, id)
    end

    def without_memory : self
      self.class.new(@agent, @prompt, @runner, nil, nil)
    end

    # -- Execution --

    def send
      {% if S == Crig::Extended %}
        agent_name = @agent.name || "Unnamed Agent"
        preamble_text = @agent.preamble

        agent_span = Crig::Span.current.disabled? ? Crig::Span.for_tracer("crig", "invoke_agent") : Crig::Span.current
        agent_span.set_attribute(Crig::Telemetry::GEN_AI_OPERATION_NAME, "invoke_agent")
        agent_span.set_attribute(Crig::Telemetry::GEN_AI_AGENT_NAME, agent_name)
        if preamble_text
          agent_span.set_attribute(Crig::Telemetry::GEN_AI_SYSTEM_INSTRUCTIONS, preamble_text)
        end
        if prompt_text = @prompt.rag_text
          agent_span.set_attribute(Crig::Telemetry::GEN_AI_PROMPT, prompt_text)
        end

        # Apply request-level memory to runner
        effective_history = @runner.chat_history
        memory_handle = @memory
        conv_id = @conversation_id

        if memory_handle && conv_id
          begin
            loaded = memory_handle.load(conv_id)
            effective_history = (effective_history || [] of Crig::Completion::Message) + loaded
          rescue ex : Crig::Memory::MemoryError
            raise Crig::Completion::PromptError.memory_error(ex)
          end
        end

        @runner.chat_history(effective_history) if effective_history

        result = @runner.run(@prompt)

        # Persist memory
        if memory_handle && conv_id
          if msgs = result.messages
            memory_handle.append(conv_id, msgs)
          end
        end

        agent_span.set_attribute(Crig::Telemetry::GEN_AI_COMPLETION, result.output)
        agent_span.record_token_usage(result.usage)
        agent_span.end_span
        result
      {% else %}
        extended_details.send.output
      {% end %}
    end

    def send_async
      {% if S == Crig::Extended %}
        Crig::Concurrency.run do
          send.as(Crig::PromptResponse)
        end
      {% else %}
        Crig::Concurrency.run do
          send.as(String)
        end
      {% end %}
    end
  end

  struct TypedPromptRequest(T, S, M)
    getter inner : Crig::PromptRequest(S, M)

    def initialize(@inner : Crig::PromptRequest(S, M))
    end

    def self.from_agent(agent : Crig::Agent(M), prompt : Crig::Completion::Message | String) : self
      schema = JSON.parse(%({"title":"#{T}"}))
      inner = Crig::PromptRequest(Crig::Standard, M).from_agent(agent, prompt)
      inner.runner.output_schema(schema)
      inner.runner.output_mode(Crig::OutputMode::Native)
      new(inner)
    end

    def extended_details : Crig::TypedPromptRequest(T, Crig::Extended, M)
      Crig::TypedPromptRequest(T, Crig::Extended, M).new(@inner.extended_details)
    end

    def max_turns(depth : Int) : self
      self.class.new(@inner.max_turns(depth))
    end

    def preamble(preamble : String) : self
      self.class.new(@inner.preamble(preamble))
    end

    def without_preamble : self
      self.class.new(@inner.without_preamble)
    end

    def temperature(temperature : Float64) : self
      self.class.new(@inner.temperature(temperature))
    end

    def without_temperature : self
      self.class.new(@inner.without_temperature)
    end

    def max_tokens(max_tokens : Int) : self
      self.class.new(@inner.max_tokens(max_tokens))
    end

    def without_max_tokens : self
      self.class.new(@inner.without_max_tokens)
    end

    def tool_choice(tool_choice : Completion::ToolChoice) : self
      self.class.new(@inner.tool_choice(tool_choice))
    end

    def without_tool_choice : self
      self.class.new(@inner.without_tool_choice)
    end

    def additional_params(params : JSON::Any) : self
      self.class.new(@inner.additional_params(params))
    end

    def without_additional_params : self
      self.class.new(@inner.without_additional_params)
    end

    def with_tool_concurrency(concurrency : Int) : self
      self.class.new(@inner.with_tool_concurrency(concurrency))
    end

    def with_history(history : Array(Crig::Completion::Message)) : self
      self.class.new(@inner.with_history(history))
    end

    def with_hook(hook : AgentHook) : self
      self.class.new(@inner.with_hook(hook))
    end

    def using_model(model : M) : self
      self.class.new(@inner.using_model(model))
    end

    def send
      {% if S == Crig::Extended %}
        response = @inner.send
        Crig::TypedPromptResponse(T).new(T.from_json(response.output), response.usage, response.completion_calls)
      {% else %}
        T.from_json(@inner.send)
      {% end %}
    end

    def send_async
      {% if S == Crig::Extended %}
        Crig::Concurrency.run do
          send.as(Crig::TypedPromptResponse(T))
        end
      {% else %}
        Crig::Concurrency.run do
          send.as(T)
        end
      {% end %}
    end
  end
end
