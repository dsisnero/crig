module Crig
  class ToolServerError < Exception
    def self.canceled : self
      new("Canceled")
    end

    def self.invalid_message(response : Crig::ToolServerResponse) : self
      new("InvalidMessage: #{response.kind}")
    end

    def self.toolset_error(error : Exception) : self
      new("ToolsetError: #{error.message || error.class.name}")
    end

    def self.send_error(error : Exception | String) : self
      message = error.is_a?(String) ? error : (error.message || error.class.name)
      new("SendError: #{message}")
    end
  end

  struct ToolServerRequest
    getter reply_channel : Channel(Crig::ToolServerResponse)?
    getter callback : (Crig::ToolServerResponse -> Nil)?
    getter data : ToolServerRequestMessageKind

    def initialize(
      @data : ToolServerRequestMessageKind,
      @reply_channel : Channel(Crig::ToolServerResponse)? = nil,
      @callback : (Crig::ToolServerResponse -> Nil)? = nil,
    )
    end
  end

  struct ToolServerResponse
    enum Kind
      ToolAdded
      ToolDeleted
      ToolExecuted
      ToolError
      ToolDefinitions
    end

    getter kind : Kind
    getter result : String?
    getter error : String?
    getter tool_definitions : Array(Crig::Completion::ToolDefinition)?

    def initialize(
      @kind : Kind,
      @result : String? = nil,
      @error : String? = nil,
      @tool_definitions : Array(Crig::Completion::ToolDefinition)? = nil,
    )
    end

    def self.tool_added : self
      new(Kind::ToolAdded)
    end

    def self.tool_deleted : self
      new(Kind::ToolDeleted)
    end

    def self.tool_executed(result : String) : self
      new(Kind::ToolExecuted, result: result)
    end

    def self.tool_error(error : String) : self
      new(Kind::ToolError, error: error)
    end

    def self.tool_definitions(definitions : Array(Crig::Completion::ToolDefinition)) : self
      new(Kind::ToolDefinitions, tool_definitions: definitions)
    end
  end

  struct ToolServerRequestMessageKind
    enum Kind
      AddTool
      AppendToolset
      RemoveTool
      CallTool
      GetToolDefs
    end

    getter kind : Kind
    getter tool : Crig::ToolDyn?
    getter toolset : Crig::ToolSet?
    getter tool_name : String?
    getter args : String?
    getter prompt : String?

    def initialize(
      @kind : Kind,
      @tool : Crig::ToolDyn? = nil,
      @toolset : Crig::ToolSet? = nil,
      @tool_name : String? = nil,
      @args : String? = nil,
      @prompt : String? = nil,
    )
    end

    def self.add_tool(tool : Crig::ToolDyn) : self
      new(Kind::AddTool, tool: tool)
    end

    def self.append_toolset(toolset : Crig::ToolSet) : self
      new(Kind::AppendToolset, toolset: toolset)
    end

    def self.remove_tool(tool_name : String) : self
      new(Kind::RemoveTool, tool_name: tool_name)
    end

    def self.call_tool(tool_name : String, args : String) : self
      new(Kind::CallTool, tool_name: tool_name, args: args)
    end

    def self.get_tool_defs(prompt : String?) : self
      new(Kind::GetToolDefs, prompt: prompt)
    end
  end

  class ToolServer
    include Crig::Tool::ManagedToolSink

    getter static_tool_names : Array(String)
    getter toolset : Crig::ToolSet

    # The generation each name's managed source still owns (upstream
    # `ToolServerState::managed_generations`): a refresh may change a name only
    # while the token it holds is still the one installed.
    getter managed_generations : Hash(String, Crig::Tool::ManagedToolToken)

    # The liveness probe each managed name was installed with (upstream's
    # `RegisteredTool::liveness`, which only a dynamic registration carries). A
    # registered name without a probe is live.
    @managed_liveness : Hash(String, Crig::Tool::LivenessFn)

    def visible_tool_names : Array(String)
      @static_tool_names.dup
    end

    def initialize(
      @static_tool_names : Array(String) = [] of String,
      @dynamic_tools : Array(Tuple(Int32, Proc(Crig::VectorSearchRequest, Array(Crig::VectorSearchIdResult)))) = [] of Tuple(Int32, Proc(Crig::VectorSearchRequest, Array(Crig::VectorSearchIdResult))),
      @toolset : Crig::ToolSet = Crig::ToolSet.new,
      @lock = Mutex.new(:reentrant),
      @managed_generations : Hash(String, Crig::Tool::ManagedToolToken) = {} of String => Crig::Tool::ManagedToolToken,
    )
      @managed_liveness = {} of String => Crig::Tool::LivenessFn
    end

    def self.new : self
      allocate.tap(&.initialize)
    end

    def static_tool_names(names : Array(String)) : self
      @static_tool_names = names.dup
      self
    end

    def add_tools(tools : Crig::ToolSet) : self
      @toolset = tools
      self
    end

    def add_dynamic_tools(
      dyn_tools : Array(Tuple(Int32, Proc(Crig::VectorSearchRequest, Array(Crig::VectorSearchIdResult)))),
    ) : self
      @dynamic_tools = dyn_tools.dup
      self
    end

    def tool(tool : T) : self forall T
      @toolset.add_tool(tool.as(Crig::ToolDyn))
      @static_tool_names << tool.name
      self
    end

    def rmcp_tool(tool : MCP::Protocol::Tool, client : MCP::Client::Client) : self
      rmcp_tool_with_timeout(tool, client, DEFAULT_MCP_TOOL_TIMEOUT)
    end

    # Add an MCP tool with a per-call timeout (upstream
    # `ToolServer::rmcp_tool_with_timeout`, issue #1914). Pass `nil` to make
    # the call unbounded.
    def rmcp_tool_with_timeout(tool : MCP::Protocol::Tool, client : MCP::Client::Client, timeout : Time::Span?) : self
      @toolset.add_tool(Crig::McpTool.from_mcp_server(tool, client).with_timeout(timeout))
      @static_tool_names << tool.name
      self
    end

    def dynamic_tools(sample : Int, dynamic_tools, toolset : Crig::ToolSet) : self
      @dynamic_tools << {
        sample.to_i32,
        ->(request : Crig::VectorSearchRequest) {
          dynamic_tools.top_n_ids(request)
        },
      }
      @toolset.add_tools(toolset)
      self
    end

    # Upstream alias: dynamic_tools → retrieved_tools (v0.41.0)
    def retrieved_tools(sample : Int, index, toolset : Crig::ToolSet) : self
      dynamic_tools(sample, index, toolset)
    end

    def run : Crig::ToolServerHandle
      Crig::ToolServerHandle.new("tool-server", self)
    end

    def handle_message(message : Crig::ToolServerRequest) : Crig::ToolServerResponse
      response = dispatch_message(message.data)

      if reply_channel = message.reply_channel
        reply_channel.send(response)
      end

      if callback = message.callback
        callback.call(response)
      end

      response
    end

    private def dispatch_message(data : Crig::ToolServerRequestMessageKind) : Crig::ToolServerResponse
      case data.kind
      when .add_tool?
        tool = data.tool || raise "missing tool"
        add_tool(tool)
      when .append_toolset?
        toolset = data.toolset || raise "missing toolset"
        append_toolset(toolset)
      when .remove_tool?
        tool_name = data.tool_name || raise "missing tool name"
        remove_tool(tool_name)
      when .call_tool?
        dispatch_tool_call(data)
      when .get_tool_defs?
        Crig::ToolServerResponse.tool_definitions(get_tool_definitions(data.prompt))
      else
        raise "unknown tool server request kind: #{data.kind}"
      end
    end

    private def dispatch_tool_call(data : Crig::ToolServerRequestMessageKind) : Crig::ToolServerResponse
      tool_name = data.tool_name || raise "missing tool name"
      args = data.args || raise "missing tool args"
      begin
        Crig::ToolServerResponse.tool_executed(call_tool(tool_name, args))
      rescue ex : Crig::ToolServerError
        Crig::ToolServerResponse.tool_error(ex.message || ex.class.name)
      end
    end

    def add_tool(tool : Crig::ToolDyn) : Crig::ToolServerResponse
      @lock.synchronize do
        @static_tool_names << tool.name
        @toolset.add_tool_boxed(tool)
        # A plain registration takes the name over (upstream `register`).
        @managed_generations.delete(tool.name)
        @managed_liveness.delete(tool.name)
      end
      Crig::ToolServerResponse.tool_added
    end

    def append_toolset(toolset : Crig::ToolSet) : Crig::ToolServerResponse
      @lock.synchronize do
        toolset.tools.each_key do |name|
          @static_tool_names << name unless @static_tool_names.includes?(name)
          @managed_generations.delete(name)
          @managed_liveness.delete(name)
        end
        @toolset.add_tools(toolset)
      end
      Crig::ToolServerResponse.tool_added
    end

    def remove_tool(tool_name : String) : Crig::ToolServerResponse
      @lock.synchronize do
        @static_tool_names.reject! { |name| name == tool_name }
        @toolset.delete_tool(tool_name)
        @managed_generations.delete(tool_name)
      end
      Crig::ToolServerResponse.tool_deleted
    end

    # Install the tools one refreshable source owns (upstream
    # `ToolServerHandle::add_managed`): a tool whose owner says it is gone is
    # skipped rather than installed, and every installed name answers the
    # generation this registration created.
    def add_managed_tools(tools : Array(Crig::DynamicTool)) : Hash(String, Crig::Tool::ManagedToolToken)
      @lock.synchronize do
        managed = {} of String => Crig::Tool::ManagedToolToken
        tools.each do |tool|
          next unless tool.is_live

          name = install_managed(tool)
          token = Crig::Tool::ManagedToolToken.new
          @managed_generations[name] = token
          managed[name] = token
        end
        managed
      end
    end

    # Reconcile one source's registrations with a refreshed list (upstream
    # `ToolServerHandle::reconcile_managed`): a disconnected owner's tools are
    # retired first, a name another registration has taken over since is left
    # alone, and a name this source no longer offers is removed while its
    # generation is still the installed one.
    def reconcile_managed_tools(
      expected : Hash(String, Crig::Tool::ManagedToolToken),
      tools : Array(Crig::DynamicTool),
    ) : Hash(String, Crig::Tool::ManagedToolToken)
      @lock.synchronize do
        retire_disconnected_tools
        refreshed = {} of String => Crig::Tool::ManagedToolToken
        order = [] of String
        seen = Set(String).new
        tools.each do |tool|
          next unless tool.is_live

          name = tool.name
          next unless seen.add?(name)

          mine = expected.delete(name)
          present = !@toolset.get(name).nil?
          may_register =
            if mine
              present ? @managed_generations[name]? == mine : true
            else
              !present
            end
          next unless may_register

          install_managed(tool)
          token = Crig::Tool::ManagedToolToken.new
          @managed_generations[name] = token
          refreshed[name] = token
          order << name
        end

        expected.each do |name, token|
          remove_managed(name) if @managed_generations[name]? == token
        end

        # A refreshed name moves to the end of the advertisement order, as
        # upstream's `ToolSet::move_to_end` does.
        order.each do |name|
          @static_tool_names.reject! { |known| known == name }
          @static_tool_names << name
        end
        refreshed
      end
    end

    # Retire every managed tool whose owner no longer serves it (upstream
    # `retire_disconnected_tools`), so a listing stops offering it.
    private def retire_disconnected_tools : Nil
      @lock.synchronize do
        disconnected = @managed_liveness.keys.select do |name|
          probe = @managed_liveness[name]
          !probe.call
        end
        disconnected.each { |name| remove_managed(name) }
      end
    end

    # One managed registration, always exposed (upstream `register(tool, true)`).
    private def install_managed(tool : Crig::DynamicTool) : String
      name = tool.name
      @static_tool_names << name unless @static_tool_names.includes?(name)
      @toolset.add_tool(tool.as(Crig::ToolDyn))
      @managed_liveness[name] = -> { tool.is_live }
      name
    end

    private def remove_managed(name : String) : Nil
      @static_tool_names.reject! { |known| known == name }
      @toolset.delete_tool(name)
      @managed_generations.delete(name)
      @managed_liveness.delete(name)
    end

    def call_tool(name : String, args : String, context : Tool::ToolContext? = nil) : String
      tool = @lock.synchronize do
        @toolset.get(name)
      end
      raise Crig::ToolServerError.toolset_error(Crig::ToolSetError.tool_not_found(name)) unless tool

      if ctx = context
        result = @toolset.execute(name, args, ctx)
        result.output.render
      else
        tool.call(args)
      end
    rescue ex : Crig::ToolError
      raise Crig::ToolServerError.toolset_error(Crig::ToolSetError.tool_call_error(ex))
    end

    def get_tool_definitions(text : String?) : Array(Crig::Completion::ToolDefinition)
      # Snapshot everything needed under one lock to avoid lock-storm.
      # The vector search runs outside the lock since it may involve I/O.
      dynamic_tools_snapshot, static_defs = @lock.synchronize do
        {
          @dynamic_tools.dup,
          @static_tool_names.map { |name| {name, @toolset.get(name)} }.to_a,
        }
      end

      tools = [] of Crig::Completion::ToolDefinition

      if query = text
        dynamic_tool_ids = Crig::Concurrency.map_ordered(dynamic_tools_snapshot) do |sample, index|
          request = Crig::VectorSearchRequest.builder
            .query(query)
            .samples(sample.to_u64)
            .build
          index.call(request).map(&.id).as(Array(String))
        end.flatten

        dynamic_tool_ids.each do |id|
          # Re-check under lock since tool definitions may have changed during search.
          if tool = @lock.synchronize { @toolset.get(id) }
            tools << Crig.tool_definition(tool, id)
          end
        end
      end

      static_defs.each do |name, tool|
        if tool
          tools << Crig.tool_definition(tool, name)
        end
      end

      tools
    end
  end
end
