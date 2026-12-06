module Crig
  class StreamingError < Exception
    enum Kind
      Completion
      Prompt
      Tool
      Other
    end

    getter kind : Kind
    getter completion_error : Crig::ProviderError?
    getter prompt_error : Crig::Completion::PromptError?
    getter tool_error : Exception?

    def initialize(
      message : String,
      @kind : Kind = Kind::Other,
      @completion_error : Crig::ProviderError? = nil,
      @prompt_error : Crig::Completion::PromptError? = nil,
      @tool_error : Exception? = nil,
    )
      super(message)
    end

    def self.completion(message : String) : self
      new("CompletionError: #{message}", Kind::Completion)
    end

    def self.completion(error : Crig::ProviderError) : self
      new("CompletionError: #{error.message}", Kind::Completion, completion_error: error)
    end

    def self.prompt(message : String) : self
      new("PromptError: #{message}", Kind::Prompt)
    end

    def self.prompt(error : Crig::Completion::PromptError) : self
      new("PromptError: #{error.message}", Kind::Prompt, prompt_error: error)
    end

    def self.tool(message : String) : self
      new("ToolSetError: #{message}", Kind::Tool)
    end

    def self.tool(error : Exception) : self
      new("ToolSetError: #{error.message || error.class.name}", Kind::Tool, tool_error: error)
    end
  end

  struct MultiTurnStreamingResult
    getter items : Array(Crig::MultiTurnStreamItem)

    def initialize(@items : Array(Crig::MultiTurnStreamItem))
    end
  end

  # One item of a streamed run (upstream `MultiTurnStreamItem`, #2723): a
  # provider stream item, the calls a turn commits and their results, one
  # completed completion request, a hook-rejected turn, or the run's final
  # response.
  #
  # Crystal has no enum with payloads, so the kind and its payload live side by
  # side. The pinned member names and the `type` tag follow upstream, and the
  # `StreamAssistantItem` payload is the core `Item(StreamEvent)` the reply
  # yielded.
  struct MultiTurnStreamItem
    enum Kind
      StreamAssistantItem
      ToolCall
      ToolExecutionCommitted
      ToolResult
      CompletionCall
      ModelTurnRetried
      FinalResponse
    end

    getter kind : Kind
    getter assistant_item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)?
    getter tool_call : Crig::Completion::ToolCall?
    getter tool_result : Crig::Completion::ToolResult?
    getter completion_call : Crig::CompletionCall?
    getter turn : Int64?
    getter final_response : Crig::PromptResponse?

    def initialize(
      @kind : Kind,
      @assistant_item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)? = nil,
      @tool_call : Crig::Completion::ToolCall? = nil,
      @tool_result : Crig::Completion::ToolResult? = nil,
      @completion_call : Crig::CompletionCall? = nil,
      @turn : Int64? = nil,
      @final_response : Crig::PromptResponse? = nil,
    )
    end

    def self.stream_item(item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : self
      new(Kind::StreamAssistantItem, assistant_item: item)
    end

    # A model call the turn committed to execution (upstream
    # `MultiTurnStreamItem::ToolCall`).
    def self.tool_call(call : Crig::Completion::ToolCall) : self
      new(Kind::ToolCall, tool_call: call)
    end

    # Confirmation that the tool body ran and committed (upstream
    # `MultiTurnStreamItem::ToolExecutionCommitted`).
    def self.tool_execution_committed(call : Crig::Completion::ToolCall) : self
      new(Kind::ToolExecutionCommitted, tool_call: call)
    end

    # The result of an executed (or hook-skipped) call (upstream
    # `MultiTurnStreamItem::ToolResult`).
    def self.tool_result(result : Crig::Completion::ToolResult) : self
      new(Kind::ToolResult, tool_result: result)
    end

    def self.completion_call(call : Crig::CompletionCall) : self
      new(Kind::CompletionCall, completion_call: call)
    end

    # The completed turn was rejected by a hook for retry: text and reasoning
    # emitted for `turn` were provisional.
    def self.model_turn_retried(turn : Int64) : self
      new(Kind::ModelTurnRetried, turn: turn)
    end

    def self.final_response(response : String, aggregated_usage : Crig::Completion::Usage) : self
      content = Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text(response))
      new(Kind::FinalResponse, final_response: Crig::PromptResponse.new(response, aggregated_usage, content: content))
    end

    def self.final_response_with_history(
      response : String,
      aggregated_usage : Crig::Completion::Usage,
      history : Array(Crig::Completion::Message)?,
      completion_calls : Array(Crig::CompletionCall) = [] of Crig::CompletionCall,
    ) : self
      content = Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text(response))
      new(Kind::FinalResponse, final_response: Crig::PromptResponse.new(response, aggregated_usage, history, completion_calls, content: content))
    end

    def self.final_response(response : Crig::PromptResponse) : self
      new(Kind::FinalResponse, final_response: response)
    end

    # The item's wire form (upstream `#[serde(tag = "type", rename_all =
    # "camelCase")]`): the tag names the member, and the payload sits under the
    # member's camelCase key. The port nests each payload rather than flattening
    # it as serde does for internally tagged newtype variants, so a payload's
    # own fields can never collide with the tag.
    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "type", type_wire
        case @kind
        in .stream_assistant_item?
          json.field "item" { (@assistant_item || raise "a stream item carries its payload").to_json(json) }
        in .tool_call?
          json.field "toolCall" do
            json.object { (@tool_call || raise "a tool call item carries its call").write_fields(json) }
          end
        in .tool_execution_committed?
          json.field "toolCall" do
            json.object { (@tool_call || raise "a commit item carries its call").write_fields(json) }
          end
        in .tool_result?
          json.field "toolResult" do
            json.object { (@tool_result || raise "a tool result item carries its result").write_fields(json) }
          end
        in .completion_call?
          json.field "completionCall" { (@completion_call || raise "a completion call item carries its call").to_json(json) }
        in .model_turn_retried?
          json.field "turn", @turn
        in .final_response?
          json.field "finalResponse" { (@final_response || raise "a final response item carries its response").to_json(json) }
        end
      end
    end

    # The member's wire tag.
    def type_wire : String
      case @kind
      in .stream_assistant_item?    then "streamAssistantItem"
      in .tool_call?                then "toolCall"
      in .tool_execution_committed? then "toolExecutionCommitted"
      in .tool_result?              then "toolResult"
      in .completion_call?          then "completionCall"
      in .model_turn_retried?       then "modelTurnRetried"
      in .final_response?           then "finalResponse"
      end
    end

    # Read one item, unchecked against the items around it: each provider
    # stream item reads back on its own, and a run's sequence is the consumer's
    # to check (upstream `Transcript::parse` for the provider stream). The
    # member's tag leads, as `to_json` writes it.
    # ameba:disable Metrics/CyclomaticComplexity
    def self.new(pull : JSON::PullParser) : self
      tag = nil.as(String?)
      built = nil.as(self?)
      turn = nil.as(Int64?)
      pull.read_object do |key|
        if key == "type"
          tag = pull.read_string
          next
        end
        unless tag
          raise "a stream item requires its `type` tag first"
        end
        built = case tag
                when "streamAssistantItem"
                  stream_item(Crig::Streaming::Item(Crig::Streaming::StreamEvent).new(pull)) if key == "item"
                when "toolCall", "toolExecutionCommitted", "toolResult", "completionCall", "finalResponse"
                  case key
                  when "toolCall"
                    parsed = Crig::Completion::ToolCall.new(pull)
                    tag == "toolCall" ? tool_call(parsed) : tool_execution_committed(parsed)
                  when "toolResult"
                    tool_result(Crig::Completion::ToolResult.new(pull))
                  when "completionCall"
                    completion_call(Crig::CompletionCall.new(pull))
                  when "finalResponse"
                    final_response(Crig::PromptResponse.new(pull))
                  else
                    pull.skip
                    nil
                  end
                when "modelTurnRetried"
                  if key == "turn"
                    turn = pull.read_int.to_i64
                  else
                    pull.skip
                  end
                  nil
                else
                  raise "unknown stream item type: #{tag}"
                end
      end
      if built
        return built
      end
      if tag == "modelTurnRetried"
        return model_turn_retried(turn || 0_i64)
      end
      raise "a #{tag} item is missing its payload"
    end
    # ameba:enable Metrics/CyclomaticComplexity

    # ameba:enable Metrics/CyclomaticComplexity
  end

  # Deprecated: use `agent.runner(prompt).stream()` instead.
  struct StreamingPromptRequest(M)
    getter agent : Crig::Agent(M)
    getter prompt : Crig::Completion::Message
    getter chat_history : Array(Crig::Completion::Message)?
    getter max_turns : Int32
    getter memory : Crig::Memory::ConversationMemory?
    getter conversation_id : String?
    @hooks : Array(AgentHook)?

    def initialize(
      @agent : Crig::Agent(M),
      @prompt : Crig::Completion::Message,
      @chat_history : Array(Crig::Completion::Message)? = nil,
      @max_turns : Int32 = 1,
      @memory : Crig::Memory::ConversationMemory? = nil,
      @conversation_id : String? = nil,
    )
    end

    def self.from_agent(agent : Crig::Agent(M), prompt : Crig::Completion::Message | String) : self
      prompt_message = prompt.is_a?(String) ? Crig::Completion::Message.user(prompt) : prompt
      new(agent, prompt_message, nil, agent.default_max_turns || 1, memory: agent.memory, conversation_id: agent.default_conversation_id)
    end

    def max_turns(turns : Int) : self
      self.class.new(@agent, @prompt, @chat_history, turns.to_i32, @memory, @conversation_id)
    end

    def with_history(history : Array(Crig::Completion::Message)) : self
      self.class.new(@agent, @prompt, history.dup, @max_turns, @memory, @conversation_id)
    end

    def with_hook(hook : AgentHook) : self
      @hooks = (@hooks || [] of AgentHook).tap(&.<<(hook))
      self
    end

    # Set the conversation id used to load and persist memory for this request.
    def conversation(id : String) : self
      self.class.new(@agent, @prompt, @chat_history, @max_turns, @memory, id)
    end

    # Disable conversation memory for this request.
    def without_memory : self
      self.class.new(@agent, @prompt, @chat_history, @max_turns, nil, nil)
    end

    def send_items : Crig::MultiTurnStreamingResult
      runner = @agent.runner(@prompt).max_turns(@max_turns)
      if history = @chat_history
        runner = runner.chat_history(history)
      end
      @hooks.try(&.each { |hook| runner.add_hook(hook) })
      items = [] of Crig::MultiTurnStreamItem
      channel = runner.stream(@prompt)
      while item = channel.receive?
        append_stream_item(items, item)
      end
      MultiTurnStreamingResult.new(items)
    end

    private def append_stream_item(items : Array(MultiTurnStreamItem), item : StreamItem) : Nil
      case item
      when Streaming::Item(Streaming::StreamEvent)
        items << MultiTurnStreamItem.stream_item(item)
      when StreamCompletionCall
        items << MultiTurnStreamItem.completion_call(item.call)
      when StreamToolCalls
        # The model calls the committed turn routes to execution.
        item.calls.each do |call|
          items << MultiTurnStreamItem.tool_call(call)
        end
      when StreamToolResult
        items << MultiTurnStreamItem.tool_result(tool_result_of(item))
      when StreamToolExecutionCommitted
        # Confirmation per executed call, as the pin reports the commit.
        item.calls.each do |call|
          items << MultiTurnStreamItem.tool_execution_committed(call)
        end
      when StreamModelTurnRetried
        items << MultiTurnStreamItem.model_turn_retried(item.turn.to_i64)
      when StreamDone
        items << MultiTurnStreamItem.final_response(item.response)
      when StreamError
        raise item.error
      end
    end

    # The canonical result a streamed tool execution states.
    private def tool_result_of(item : StreamToolResult) : Completion::ToolResult
      call = Completion::CallId.from_wire(item.tool_call_id || "")
      Completion::ToolResult.new(call, item.tool_name, [Completion::ToolResultContent.text(item.result)])
    end
  end

  def self.stream_to_stdout(stream : Crig::MultiTurnStreamingResult, io : IO = STDOUT) : Crig::PromptResponse
    final_res = Crig::PromptResponse.empty
    io.print("Response: ")
    stream.items.each do |content|
      case content.kind
      in .stream_assistant_item?
        if assistant_item = content.assistant_item
          if event = assistant_item.event
            case event.event
            in .text?, .reasoning?
              io.print(event.text || "")
              io.flush
            in .start?, .arguments?, .end?
            end
          end
        end
      in .tool_call?
      in .tool_execution_committed?
      in .tool_result?
      in .completion_call?
      in .model_turn_retried?
      in .final_response?
        final_res = content.final_response || final_res
      end
    end

    final_res
  end
end
