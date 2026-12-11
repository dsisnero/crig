module Crig
  UNKNOWN_AGENT_NAME = "Unnamed Agent"
  AGENT_TOOL_NAME    = "agent_tool"

  struct AgentToolArgs
    include JSON::Serializable

    getter prompt : String

    def initialize(@prompt : String)
    end
  end

  struct ToolServerHandle
    include Crig::Tool::ManagedToolSink

    getter id : String

    @resolver : Proc(String, String, String)?

    def initialize(
      @id : String,
      @server : Crig::ToolServer? = nil,
      @inbox : Channel(Crig::ToolServerRequest)? = nil,
      @resolver : Proc(String, String, String)? = nil,
    )
    end

    def self.with_resolver(id : String, resolver : Proc(String, String, String)) : self
      new(id, resolver: resolver)
    end

    def call_tool(name : String, arguments : String) : String
      # Resolver-based handle: call the resolver proc directly
      if resolver = @resolver
        return resolver.call(name, arguments)
      end

      # Call the server directly if connected (avoids inbox fiber for tool calls)
      if server = @server
        return server.call_tool(name, arguments)
      end

      response = request(Crig::ToolServerRequestMessageKind.call_tool(name, arguments)) ||
                 raise Crig::ToolServerError.send_error("Tool server handle '#{@id}' is not attached to a server")
      if response.kind.tool_executed?
        result = response.result
        return result if result
      end
      if response.kind.tool_error? && (error = response.error)
        raise Crig::ToolServerError.toolset_error(Crig::ToolSetError.tool_call_error(Exception.new(error)))
      end
      raise Crig::ToolServerError.invalid_message(response)
    end

    def execute(name : String, arguments : String, context : Tool::ToolContext) : Tool::ToolResult
      context.clear_dispatch_result
      dispatch_context = context.for_dispatch

      result = begin
        if resolver = @resolver
          result_text = resolver.call(name, arguments)
          Tool::ToolResult.success(Tool::ToolOutput.text(result_text))
        elsif server = @server
          result_text = server.call_tool(name, arguments, dispatch_context)
          Tool::ToolResult.success(Tool::ToolOutput.text(result_text))
        else
          response = request(Crig::ToolServerRequestMessageKind.call_tool(name, arguments)) ||
                     raise Crig::ToolServerError.send_error("Tool server handle '#{@id}' is not attached to a server")
          if response.kind.tool_executed?
            Tool::ToolResult.success(Tool::ToolOutput.text(response.result || ""))
          elsif response.kind.tool_error? && (error = response.error)
            Tool::ToolResult.failed(Tool::ToolExecutionError.provider(error))
          else
            raise Crig::ToolServerError.invalid_message(response)
          end
        end
      rescue ex
        Tool::ToolResult.failed(Tool::ToolExecutionError.provider(ex.message || "tool execution failed"))
      end

      context.accept_dispatch_result(dispatch_context)
      result
    end

    def add_tool(tool : Crig::ToolDyn) : Nil
      if server = @server
        response = server.add_tool(tool)
        raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_added?
        return
      end

      response = request(Crig::ToolServerRequestMessageKind.add_tool(tool)) ||
                 raise Crig::ToolServerError.send_error("Tool server handle '#{@id}' is not attached to a server")
      raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_added?
    end

    def append_toolset(toolset : Crig::ToolSet) : Nil
      if server = @server
        response = server.append_toolset(toolset)
        raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_added?
        return
      end

      response = request(Crig::ToolServerRequestMessageKind.append_toolset(toolset)) ||
                 raise Crig::ToolServerError.send_error("Tool server handle '#{@id}' is not attached to a server")
      raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_added?
    end

    def remove_tool(tool_name : String) : Nil
      if server = @server
        response = server.remove_tool(tool_name)
        raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_deleted?
        return
      end

      response = request(Crig::ToolServerRequestMessageKind.remove_tool(tool_name)) ||
                 raise Crig::ToolServerError.send_error("Tool server handle '#{@id}' is not attached to a server")
      raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_deleted?
    end

    # Install the tools one refreshable source owns (upstream
    # `ToolServerHandle`'s managed sink): the hosting server holds the registry,
    # so a handle built by `ToolServer#run` syncs into it. A handle that reaches
    # its server only over an inbox has no managed protocol and refuses.
    def add_managed_tools(tools : Array(Crig::DynamicTool)) : Hash(String, Crig::Tool::ManagedToolToken)
      server = attached_server
      server.add_managed_tools(tools)
    end

    # Reconcile one source's registrations with a refreshed list, generation by
    # generation. See `ToolServer#reconcile_managed_tools`.
    def reconcile_managed_tools(
      expected : Hash(String, Crig::Tool::ManagedToolToken),
      tools : Array(Crig::DynamicTool),
    ) : Hash(String, Crig::Tool::ManagedToolToken)
      server = attached_server
      server.reconcile_managed_tools(expected, tools)
    end

    private def attached_server : Crig::ToolServer
      server = @server
      raise Crig::ToolServerError.send_error(
        "Tool server handle '#{@id}' is not attached to a server",
      ) if server.nil?

      server
    end

    def get_tool_defs(prompt : String?) : Array(Crig::Completion::ToolDefinition)
      # Resolver-based handle: tools are defined by the model, not pre-registered
      return [] of Crig::Completion::ToolDefinition if @resolver

      if server = @server
        return server.get_tool_definitions(prompt)
      end

      response = request(Crig::ToolServerRequestMessageKind.get_tool_defs(prompt)) ||
                 raise Crig::ToolServerError.send_error("Tool server handle '#{@id}' is not attached to a server")
      definitions = response.tool_definitions
      raise Crig::ToolServerError.invalid_message(response) unless response.kind.tool_definitions? && definitions
      definitions
    end

    private def request(kind : Crig::ToolServerRequestMessageKind) : Crig::ToolServerResponse?
      if inbox = @inbox
        reply_channel = Channel(Crig::ToolServerResponse).new(1)
        begin
          inbox.send(Crig::ToolServerRequest.new(kind, reply_channel))
        rescue Channel::ClosedError
          raise Crig::ToolServerError.send_error("Tool server inbox is closed")
        end

        begin
          return reply_channel.receive
        rescue Channel::ClosedError
          raise Crig::ToolServerError.canceled
        end
      end

      if server = @server
        return server.handle_message(Crig::ToolServerRequest.new(kind))
      end

      nil
    end
  end

  struct NoToolConfig
  end

  struct WithBuilderTools
    getter static_tools : Array(Crig::Completion::ToolDefinition)

    def initialize(@static_tools : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition)
    end
  end

  struct WithToolServerHandle
    getter handle : ToolServerHandle

    def initialize(@handle : ToolServerHandle)
    end
  end

  struct DynamicContextSource
    getter sample : Int32

    def initialize(@sample : Int32, @resolver : Crig::VectorSearchRequest -> Array(Crig::VectorSearchResult(JSON::Any)))
    end

    def search(request : Crig::VectorSearchRequest) : Array(Crig::VectorSearchResult(JSON::Any))
      @resolver.call(request)
    end
  end

  alias DynamicContextStore = Array(DynamicContextSource)

  struct DynamicToolSource
    getter sample : Int32
    getter tools : Array(Crig::Completion::ToolDefinition)

    def initialize(
      @sample : Int32,
      @tools : Array(Crig::Completion::ToolDefinition),
      @resolver : Crig::VectorSearchRequest -> Array(Crig::VectorSearchResult(JSON::Any)),
    )
    end

    def search(request : Crig::VectorSearchRequest) : Array(Crig::VectorSearchResult(JSON::Any))
      @resolver.call(request)
    end
  end

  struct OutputSchemaBuilder(T)
    def self.build : JSON::Any
      JSON.parse(
        JSON.build do |json|
          json.object do
            {% begin %}
              Crig::ToolMacro.json_schema_for({{ @type.type_vars[0] }})
            {% end %}
          end
        end
      )
    end
  end

  struct Agent(M)
    include StreamingPrompt(M)
    include StreamingChat(M)

    getter model : M
    getter name : String?
    getter description : String?
    getter preamble : String?
    getter static_context : Array(Crig::Completion::Request::Document)
    getter dynamic_context : Array(DynamicContextSource)
    getter static_tools : Array(Crig::Completion::ToolDefinition)
    getter dynamic_tools : Array(DynamicToolSource)
    getter tool_server_handle : ToolServerHandle?
    getter additional_params : JSON::Any?
    getter max_tokens : Int64?
    getter default_max_turns : Int32?
    getter temperature : Float64?
    getter tool_choice : Crig::Completion::ToolChoice?
    getter output_schema : JSON::Any?
    getter memory : Crig::Memory::ConversationMemory?
    getter default_conversation_id : String?
    @hooks_arr : Array(AgentHook)? = nil

    def initialize(
      @model : M,
      @name : String? = nil,
      @description : String? = nil,
      @preamble : String? = nil,
      @static_context : Array(Crig::Completion::Request::Document) = [] of Crig::Completion::Request::Document,
      @dynamic_context : Array(DynamicContextSource) = [] of DynamicContextSource,
      @static_tools : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition,
      @dynamic_tools : Array(DynamicToolSource) = [] of DynamicToolSource,
      @tool_server_handle : ToolServerHandle? = nil,
      @additional_params : JSON::Any? = nil,
      @max_tokens : Int64? = nil,
      @default_max_turns : Int32? = nil,
      @temperature : Float64? = nil,
      @tool_choice : Crig::Completion::ToolChoice? = nil,
      @output_schema : JSON::Any? = nil,
      @memory : Crig::Memory::ConversationMemory? = nil,
      @default_conversation_id : String? = nil,
    )
    end

    def resolved_name : String
      @name || UNKNOWN_AGENT_NAME
    end

    # Replaces the default model for runners created after this call. Existing
    # runners retain the model value captured when `runner` constructed them.
    # Runtime-erased `ModelHandle` agents can therefore change providers
    # without changing their Crystal type.
    # Fluent mutation mirrors the mutable upstream `set_model` API.
    def set_model(model : M) : self # ameba:disable Naming/AccessorMethodName
      @model = model
      self
    end

    def name : String
      @name || AGENT_TOOL_NAME
    end

    def tool_description : String
      "Prompt a sub-agent to do a task for you.\n\nAgent name: #{resolved_name}\nAgent description: #{@description || ""}\nAgent system prompt: #{@preamble || ""}"
    end

    def tool_parameters : JSON::Any
      JSON.parse(%({"type":"object","properties":{"prompt":{"type":"string","description":"The prompt for the agent to call."}},"required":["prompt"]}))
    end

    def call(args : Crig::AgentToolArgs) : String
      msg = Crig::Completion::Message.user(args.prompt)
      runner(msg).run(msg).output
    end

    def call(args : String) : String
      parsed = Crig::AgentToolArgs.from_json(args)
      call(parsed)
    rescue ex : JSON::ParseException | JSON::SerializableError
      raise Crig::ToolError.json_error(ex)
    end

    # Convert this agent into a runtime-defined tool.
    #
    # The configured agent name becomes the tool name. Unnamed agents use
    # `agent_tool`. This matches upstream `Agent::into_tool`.
    def into_tool : DynamicTool
      name = @name || AGENT_TOOL_NAME
      description = tool_description
      parameters = tool_parameters
      agent = self

      DynamicTool.new(name, description, parameters) do |args, context|
        parsed = Crig::AgentToolArgs.from_json(args)
        prompt = Crig::Completion::Message.user(parsed.prompt)
        inherited = context.inbound_only
        runner = agent.runner(prompt)
        runner.tool_context(inherited)
        output = runner.run(prompt).output
        Tool::ToolResult.success(Tool::ToolOutput.text(output))
      rescue ex : Crig::ToolError
        Tool::ToolResult.failed(Tool::ToolExecutionError.provider(ex.message || "agent tool failed"))
      rescue ex : Exception
        Tool::ToolResult.failed(Tool::ToolExecutionError.provider(ex.message || "agent tool failed"))
      end
    end

    # Build a raw completion request from agent config. Used by the deprecated
    # streaming prompt request. Upstream has no public `Agent#completion`/
    # `Agent#stream_completion` — execution goes through the runner.
    def build_completion_request(
      prompt : Crig::Completion::Message | String,
      chat_history : Array(Crig::Completion::Message) = [] of Crig::Completion::Message,
    ) : Crig::Completion::Request::CompletionRequestBuilder
      prompt_message = prompt.is_a?(String) ? Crig::Completion::Message.user(prompt) : prompt

      builder = @model.completion_request(prompt_message)
        .messages(chat_history)
        .temperature_opt(@temperature)
        .max_tokens_opt(@max_tokens)
        .additional_params_opt(@additional_params)
        .output_schema_opt(@output_schema)
        .documents(@static_context)
        .tools(@static_tools)

      builder = if preamble = @preamble
                  builder.preamble(preamble)
                else
                  builder
                end

      builder = if tool_choice = @tool_choice
                  builder.tool_choice(tool_choice)
                else
                  builder
                end

      rag_text = prompt_message.rag_text || begin
        text = nil
        chat_history.reverse_each do |message|
          if candidate = message.rag_text
            text = candidate
            break
          end
        end
        text
      end
      return builder unless rag_text

      builder.documents(dynamic_context_documents(rag_text))
        .tools(dynamic_tool_definitions(rag_text))
    end

    def prompt(prompt : Crig::Completion::Message | String) : Crig::PromptRequest(Crig::Standard, M)
      Crig::PromptRequest(Crig::Standard, M).from_agent(self, prompt)
    end

    # Create a runner for this agent using the new v0.39.0 architecture.
    # The runner drives the AgentRun state machine with hook dispatch.
    def runner(prompt : Crig::Completion::Message) : AgentRunner(M)
      runner = AgentRunner(M).new(@model)
      if p = @preamble
        runner = runner.preamble(p)
      end
      if t = @temperature
        runner = runner.temperature(t)
      end
      if mt = @max_tokens
        runner = runner.max_tokens(mt.to_u64)
      end
      if tc = @tool_choice
        runner = runner.tool_choice(tc)
      end
      if tsh = @tool_server_handle
        runner = runner.tool_server_handle(tsh)
      end
      runner = runner.max_turns(@default_max_turns || 1)
      runner = runner.static_tools(@static_tools)
      if !@static_context.empty?
        runner = runner.static_context(@static_context)
      end
      if os = @output_schema
        runner = runner.output_schema(os)
      end
      if ap = @additional_params
        runner = runner.additional_params(ap)
      end
      if hl = @hooks_arr
        hl.each { |hook| runner = runner.add_hook(hook) }
      end
      runner
    end

    def add_hook(hook : AgentHook) : self
      @hooks_arr = (@hooks_arr || [] of AgentHook).tap(&.<<(hook))
      self
    end

    # Select this agent's model deterministically (Chronicle's routed
    # execution; see `Crig::Routing`): every turn asks `policy`, and the
    # model it names answers. A prompt no route matches keeps the model the run
    # would have used without routing, so an agent built like this differs from
    # a normally-selected one only on the prompts the policy was written for.
    #
    # Returns this agent; `hook` reaches the decisions the run made.
    def model_routing(policy : Crig::Routing::Policy, hook : Crig::Routing::Hook? = nil) : self
      add_hook(hook || Crig::Routing::Hook.new(Crig::Routing::Router.new(policy)))
    end

    def prompt(prompt : Crig::Completion::Image | Crig::Completion::Audio | Crig::Completion::Document | Crig::Completion::UserContent) : Crig::PromptRequest(Crig::Standard, M)
      prompt(Crig::Completion::Message.from(prompt))
    end

    def chat(
      prompt : Crig::Completion::Message | String,
      chat_history : Array(Crig::Completion::Message),
    ) : String
      self.prompt(prompt).with_history(chat_history).send
    end

    def prompt_typed(type : T.class, prompt : Crig::Completion::Message | String) : Crig::TypedPromptRequest(T, Crig::Standard, M) forall T
      Crig::TypedPromptRequest(T, Crig::Standard, M).from_agent(self, prompt)
    end

    # Deprecated: use `runner(prompt).stream` instead.
    def stream_prompt(prompt : Crig::Completion::Message | String) : Crig::StreamingPromptRequest(M)
      Crig::StreamingPromptRequest(M).from_agent(self, prompt)
    end

    # Deprecated: use `runner(prompt).stream` instead.
    def stream_prompt(prompt : Crig::Completion::Image | Crig::Completion::Audio | Crig::Completion::Document | Crig::Completion::UserContent) : Crig::StreamingPromptRequest(M)
      stream_prompt(Crig::Completion::Message.from(prompt))
    end

    # Deprecated: use `runner(prompt).history(history).stream` instead.
    def stream_chat(
      prompt : Crig::Completion::Message | String,
      chat_history : Array(Crig::Completion::Message),
    ) : Crig::StreamingPromptRequest(M)
      stream_prompt(prompt).with_history(chat_history)
    end

    private def dynamic_context_documents(text : String) : Array(Crig::Completion::Request::Document)
      Crig::Concurrency.map_ordered(@dynamic_context) do |source|
        request = Crig::VectorSearchRequest.new(text, source.sample.to_u64)
        source.search(request).map do |result|
          Crig::Completion::Request::Document.new(result.id, result.document.to_s)
        end
      end.flatten
    end

    private def dynamic_tool_definitions(text : String) : Array(Crig::Completion::ToolDefinition)
      tool_map = {} of String => Crig::Completion::ToolDefinition

      matches = Crig::Concurrency.map_ordered(@dynamic_tools) do |source|
        request = Crig::VectorSearchRequest.new(text, source.sample.to_u64)
        source.search(request).empty? ? nil : source.tools
      end

      matches.each do |tools|
        next unless tools
        tools.each do |tool|
          tool_map[tool.name.to_s] = tool
        end
      end

      tool_map.values
    end
  end

  struct AgentToolAdapter
    include Crig::ToolDyn

    getter name : String
    @desc : String
    @params : JSON::Any
    @callable : String -> String

    def initialize(name : String, @desc : String, @params : JSON::Any, &@callable : String -> String)
      @name = name
    end

    # Legacy alias for `Agent#into_tool` — kept for backward compatibility.
    def self.new(agent : Agent(M)) : self forall M
      dynamic = agent.into_tool
      new(
        dynamic.name,
        dynamic.description,
        dynamic.parameters,
      ) { |args| dynamic.call(args) }
    end

    def description : String
      @desc
    end

    def parameters : JSON::Any
      @params
    end

    def call(args : String) : String
      @callable.call(args)
    end
  end

  # Builder for the core agent runtime.
  # AgentBuilder is the main ergonomic surface for composing preambles, context,
  # tools, dynamic retrieval, output schemas, and generation parameters before
  # producing a concrete Agent.
  struct AgentBuilder(M)
    getter model : M
    getter name_value : String?
    getter description_value : String?
    getter preamble_value : String?
    getter static_context_value : Array(Crig::Completion::Request::Document)
    getter dynamic_context_value : Array(DynamicContextSource)
    getter static_tools_value : Array(Crig::Completion::ToolDefinition)
    getter dynamic_tools_value : Array(DynamicToolSource)
    getter tool_server_handle_value : ToolServerHandle?
    getter additional_params_value : JSON::Any?
    getter max_tokens_value : Int64?
    getter default_max_turns_value : Int32?
    getter temperature_value : Float64?
    getter tool_choice_value : Crig::Completion::ToolChoice?
    getter output_schema_value : JSON::Any?
    getter memory_value : Crig::Memory::ConversationMemory?
    getter default_conversation_id_value : String?
    getter hook_value : AgentHook?

    def initialize(
      @model : M,
      @name_value : String? = nil,
      @description_value : String? = nil,
      @preamble_value : String? = nil,
      @static_context_value : Array(Crig::Completion::Request::Document) = [] of Crig::Completion::Request::Document,
      @dynamic_context_value : Array(DynamicContextSource) = [] of DynamicContextSource,
      @static_tools_value : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition,
      @dynamic_tools_value : Array(DynamicToolSource) = [] of DynamicToolSource,
      @tool_server_handle_value : ToolServerHandle? = nil,
      @additional_params_value : JSON::Any? = nil,
      @max_tokens_value : Int64? = nil,
      @default_max_turns_value : Int32? = nil,
      @temperature_value : Float64? = nil,
      @tool_choice_value : Crig::Completion::ToolChoice? = nil,
      @output_schema_value : JSON::Any? = nil,
      @memory_value : Crig::Memory::ConversationMemory? = nil,
      @default_conversation_id_value : String? = nil,
      @hook_value : AgentHook? = nil,
    )
    end

    def name(name : String) : self
      self.class.new(@model, name, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def description(description : String) : self
      self.class.new(@model, @name_value, description, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def preamble(preamble : String) : self
      self.class.new(@model, @name_value, @description_value, preamble, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def without_preamble : self
      self.class.new(@model, @name_value, @description_value, nil, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def append_preamble(doc : String) : self
      current = @preamble_value || ""
      self.class.new(@model, @name_value, @description_value, "#{current}\n#{doc}", @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Add static context that will be normalized into request documents.
    def context(doc : String) : self
      document = Crig::Completion::Request::Document.new(
        "static_doc_#{@static_context_value.size}",
        doc,
      )
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value + [document], @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Register a dynamic context source queried at prompt time.
    def dynamic_context(sample : Int32, dynamic_context) : self
      resolver = ->(request : Crig::VectorSearchRequest) do
        dynamic_context.top_n_results(request)
      end
      source = DynamicContextSource.new(sample, resolver)
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value + [source], @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Add a tool definition directly without an executable runtime implementation.
    def tool(tool : Crig::Completion::ToolDefinition) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value + [tool], @dynamic_tools_value, nil, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Add an executable tool and route it through the shared tool server runtime.
    def tool(tool : Crig::ToolDyn) : self
      handle = tool_server_handle_for_builder
      handle.add_tool(tool)
      self.class.new(
        @model,
        @name_value,
        @description_value,
        @preamble_value,
        @static_context_value,
        @dynamic_context_value,
        @static_tools_value + [Crig.tool_definition(tool)],
        @dynamic_tools_value,
        handle,
        @additional_params_value,
        @max_tokens_value,
        @default_max_turns_value,
        @temperature_value,
        @tool_choice_value,
        @output_schema_value,
      )
    end

    # Add a nested agent as a callable tool (upstream `into_tool`).
    def tool(tool : Crig::Agent(T)) : self forall T
      dynamic = tool.into_tool
      handle = tool_server_handle_for_builder
      handle.add_tool(dynamic)
      self.class.new(
        @model,
        @name_value,
        @description_value,
        @preamble_value,
        @static_context_value,
        @dynamic_context_value,
        @static_tools_value + [Crig.tool_definition(dynamic)],
        @dynamic_tools_value,
        handle,
        @additional_params_value,
        @max_tokens_value,
        @default_max_turns_value,
        @temperature_value,
        @tool_choice_value,
        @output_schema_value,
      )
    end

    # Deprecated: use repeated .tool(...) calls instead.
    # tools(Vec) was removed in upstream v0.41.0 — prefer .tool(...) for clarity.
    def tools(tools : Array(Crig::Completion::ToolDefinition)) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value + tools, @dynamic_tools_value, nil, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Deprecated: use repeated .tool(...) calls instead.
    def tools(tools : Array(Crig::ToolDyn)) : self
      handle = tool_server_handle_for_builder
      tools.each { |tool| handle.add_tool(tool) }
      self.class.new(
        @model,
        @name_value,
        @description_value,
        @preamble_value,
        @static_context_value,
        @dynamic_context_value,
        @static_tools_value + tools.map { |tool| Crig.tool_definition(tool) },
        @dynamic_tools_value,
        handle,
        @additional_params_value,
        @max_tokens_value,
        @default_max_turns_value,
        @temperature_value,
        @tool_choice_value,
        @output_schema_value,
      )
    end

    # Deprecated: use repeated .tool(...) calls instead.
    def tools(tools : Array(Crig::Agent(T))) : self forall T
      handle = tool_server_handle_for_builder
      dynamics = tools.map(&.into_tool)
      dynamics.each { |tool| handle.add_tool(tool) }
      self.class.new(
        @model,
        @name_value,
        @description_value,
        @preamble_value,
        @static_context_value,
        @dynamic_context_value,
        @static_tools_value + dynamics.map { |a| Crig.tool_definition(a) },
        @dynamic_tools_value,
        handle,
        @additional_params_value,
        @max_tokens_value,
        @default_max_turns_value,
        @temperature_value,
        @tool_choice_value,
        @output_schema_value,
      )
    end

    def rmcp_tool(tool : MCP::Protocol::Tool, client : MCP::Client::Client) : self
      rmcp_tool_with_timeout(tool, client, DEFAULT_MCP_TOOL_TIMEOUT)
    end

    # Add an MCP tool with a per-call timeout (upstream
    # `AgentBuilder::rmcp_tool_with_timeout`, issue #1914). Pass `nil` to make
    # the call unbounded.
    def rmcp_tool_with_timeout(tool : MCP::Protocol::Tool, client : MCP::Client::Client, timeout : Time::Span?) : self
      handle = tool_server_handle_for_builder
      handle.add_tool(Crig::McpTool.from_mcp_server(tool, client).with_timeout(timeout))
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, handle, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def rmcp_tools(tools : Array(MCP::Protocol::Tool), client : MCP::Client::Client) : self
      rmcp_tools_with_timeout(tools, client, DEFAULT_MCP_TOOL_TIMEOUT)
    end

    # Add MCP tools, each with a per-call timeout (upstream
    # `AgentBuilder::rmcp_tools_with_timeout`). Pass `nil` for unbounded calls.
    def rmcp_tools_with_timeout(tools : Array(MCP::Protocol::Tool), client : MCP::Client::Client, timeout : Time::Span?) : self
      handle = tool_server_handle_for_builder
      tools.each do |tool|
        handle.add_tool(Crig::McpTool.from_mcp_server(tool, client).with_timeout(timeout))
      end
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, handle, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Register a dynamic tool source queried from vector search at prompt time.
    def dynamic_tools(sample : Int32, dynamic_tools, tools : Array(Crig::Completion::ToolDefinition)) : self
      resolver = ->(request : Crig::VectorSearchRequest) do
        dynamic_tools.top_n_results(request)
      end
      source = DynamicToolSource.new(sample, tools, resolver)
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value + [source], nil, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    # Upstream alias: dynamic_tools → retrieved_tools (v0.41.0)
    def retrieved_tools(sample : Int32, index, tools : Array(Crig::Completion::ToolDefinition)) : self
      dynamic_tools(sample, index, tools)
    end

    # Register a dynamic tool source queried from vector search at prompt time
    # using the same ToolSet-oriented surface as the upstream Rust builder.
    def dynamic_tools(sample : Int32, dynamic_tools, toolset : Crig::ToolSet) : self
      dynamic_tools(sample, dynamic_tools, toolset.get_tool_definitions)
    end

    # Upstream alias: dynamic_tools → retrieved_tools for ToolSet variant (v0.41.0)
    def retrieved_tools(sample : Int32, index, toolset : Crig::ToolSet) : self
      dynamic_tools(sample, index, toolset)
    end

    def tool_server_handle(handle : ToolServerHandle) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, handle, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    private def tool_server_handle_for_builder : ToolServerHandle
      @tool_server_handle_value || Crig::ToolServer.new.run
    end

    def additional_params(params : JSON::Any) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, Crig::JSONUtils.merge_params(@additional_params_value, params), @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def max_tokens(max_tokens : Int64) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, max_tokens, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def default_max_turns(default_max_turns : Int32) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, default_max_turns, @temperature_value, @tool_choice_value, @output_schema_value)
    end

    def temperature(temperature : Float64) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, temperature, @tool_choice_value, @output_schema_value)
    end

    def tool_choice(tool_choice : Crig::Completion::ToolChoice) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, tool_choice, @output_schema_value)
    end

    def output_schema(output_schema : JSON::Any) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, output_schema)
    end

    # Build a JSON schema from a Crystal type for structured output requests.
    def output_schema(type : T.class) : self forall T
      _ = type
      output_schema(Crig::OutputSchemaBuilder(T).build)
    end

    # Attach a ConversationMemory backend.
    # When set, the agent will automatically load prior conversation history before
    # sending a prompt and append new messages after a successful turn. A
    # conversation_id must be supplied either via #conversation_id on the builder
    # or per-request via PromptRequest#conversation. If neither is set, memory is
    # silently bypassed.
    def memory(memory : Crig::Memory::ConversationMemory) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value, memory, @default_conversation_id_value)
    end

    # Set a default conversation id used when none is provided per-request.
    # Can be overridden per-request via PromptRequest#conversation.
    def conversation_id(id : String) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value, @memory_value, id)
    end

    def hook(hook : AgentHook) : self
      self.class.new(@model, @name_value, @description_value, @preamble_value, @static_context_value, @dynamic_context_value, @static_tools_value, @dynamic_tools_value, @tool_server_handle_value, @additional_params_value, @max_tokens_value, @default_max_turns_value, @temperature_value, @tool_choice_value, @output_schema_value, @memory_value, @default_conversation_id_value, hook)
    end

    def build : Agent(M)
      if @static_tools_value.any? { |tool| tool.name == "submit" }
        raise "tool `submit` conflicts with the structured-output tool reserved for extractors"
      end
      agent = Agent(M).new(
        @model,
        name: @name_value,
        description: @description_value,
        preamble: @preamble_value,
        static_context: @static_context_value,
        dynamic_context: @dynamic_context_value,
        static_tools: @static_tools_value,
        dynamic_tools: @dynamic_tools_value,
        tool_server_handle: @tool_server_handle_value,
        additional_params: @additional_params_value,
        max_tokens: @max_tokens_value,
        default_max_turns: @default_max_turns_value,
        temperature: @temperature_value,
        tool_choice: @tool_choice_value,
        output_schema: @output_schema_value,
        memory: @memory_value,
        default_conversation_id: @default_conversation_id_value,
      )
      if h = @hook_value
        agent.add_hook(h)
      end
      agent
    end
  end
end
