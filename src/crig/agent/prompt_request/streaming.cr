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

  struct MultiTurnStreamingResult(R)
    getter items : Array(Crig::MultiTurnStreamItem(R))

    def initialize(@items : Array(Crig::MultiTurnStreamItem(R)))
    end
  end

  struct MultiTurnStreamItem(R)
    enum Kind
      StreamAssistantItem
      StreamUserItem
      ToolExecutionCommitted
      CompletionCall
      FinalResponse
    end

    getter kind : Kind
    getter assistant_item : Crig::StreamedAssistantContent(R)?
    getter user_item : Crig::StreamedUserContent?
    getter tool_results : Array(Crig::Completion::UserContent)?
    getter completion_call : Crig::CompletionCall?
    getter final_response : Crig::PromptResponse?

    def initialize(
      @kind : Kind,
      @assistant_item : Crig::StreamedAssistantContent(R)? = nil,
      @user_item : Crig::StreamedUserContent? = nil,
      @tool_results : Array(Crig::Completion::UserContent)? = nil,
      @completion_call : Crig::CompletionCall? = nil,
      @final_response : Crig::PromptResponse? = nil,
    )
    end

    def self.stream_item(item : Crig::StreamedAssistantContent(R)) : self
      new(Kind::StreamAssistantItem, assistant_item: item)
    end

    def self.tool_execution_committed(results : Array(Crig::Completion::UserContent)) : self
      new(Kind::ToolExecutionCommitted, tool_results: results)
    end

    def self.stream_user_item(item : Crig::StreamedUserContent) : self
      new(Kind::StreamUserItem, user_item: item)
    end

    def self.completion_call(call : Crig::CompletionCall) : self
      new(Kind::CompletionCall, completion_call: call)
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

    def send_items : Crig::MultiTurnStreamingResult(Crig::PromptResponse)
      runner = @agent.runner(@prompt).max_turns(@max_turns)
      if history = @chat_history
        runner = runner.chat_history(history)
      end
      @hooks.try(&.each { |hook| runner.add_hook(hook) })
      items = [] of Crig::MultiTurnStreamItem(Crig::PromptResponse)
      channel = runner.stream(@prompt)
      while item = channel.receive?
        append_stream_item(items, item)
      end
      MultiTurnStreamingResult(PromptResponse).new(items)
    end

    private def append_stream_item(items : Array(MultiTurnStreamItem(PromptResponse)), item : StreamItem) : Nil
      case item
      when StreamCompletionCall
        items << MultiTurnStreamItem(PromptResponse).completion_call(item.call)
      when StreamUnknown
        content = StreamedAssistantContent(PromptResponse).unknown(item.payload.value)
        items << MultiTurnStreamItem(PromptResponse).stream_item(content)
      when StreamTextDelta
        content = StreamedAssistantContent(PromptResponse).text(item.delta)
        items << MultiTurnStreamItem(PromptResponse).stream_item(content)
      when StreamReasoningDelta
        content = StreamedAssistantContent(PromptResponse).reasoning_delta(item.reasoning_id, item.delta)
        items << MultiTurnStreamItem(PromptResponse).stream_item(content)
      when StreamToolCallDelta
        content = StreamedAssistantContent(PromptResponse).tool_call_delta(item.tool_call_id, item.tool_call_id, ToolCallDeltaContent.delta(item.arguments))
        items << MultiTurnStreamItem(PromptResponse).stream_item(content)
      when StreamToolCall
        content = StreamedAssistantContent(PromptResponse).tool_call(item.call, item.call.id)
        items << MultiTurnStreamItem(PromptResponse).stream_item(content)
      when StreamToolResult
        append_tool_result(items, item)
      when StreamToolExecutionCommitted
        items << MultiTurnStreamItem(PromptResponse).tool_execution_committed(item.tool_results)
      when StreamDone
        items << MultiTurnStreamItem(PromptResponse).final_response(item.response)
      when StreamError
        raise item.error
      end
    end

    private def append_tool_result(items : Array(MultiTurnStreamItem(PromptResponse)), item : StreamToolResult) : Nil
      id = item.tool_call_id || ""
      result = Completion::ToolResult.new(id, item.tool_name, [Completion::ToolResultContent.text(item.result)])
      items << MultiTurnStreamItem(PromptResponse).stream_user_item(StreamedUserContent.tool_result(result, id))
    end

    def send : Crig::StreamingCompletionResponse(Crig::PromptResponse)
      items = send_items
      final_response = items.items.last.final_response || Crig::PromptResponse.empty
      chunks = items.items.compact_map do |item|
        item.assistant_item.try(&.text).try(&.text)
      end
      Crig::StreamingCompletionResponse(Crig::PromptResponse).new(chunks, final_response)
    end

    def send_async : Channel(Crig::Concurrency::Result(Crig::StreamingCompletionResponse(Crig::PromptResponse)))
      Crig::Concurrency.run do
        send
      end
    end
  end

  def self.tool_result_to_user_message(
    id : String,
    call_id : String?,
    tool_result : String,
  ) : Crig::Completion::Message
    content = Crig::Completion::ToolResultContent.from_tool_output(tool_result)
    user_content = if call_id
                     Crig::Completion::UserContent.tool_result_with_call_id(id, call_id, content)
                   else
                     Crig::Completion::UserContent.tool_result(id, content)
                   end

    Crig::Completion::Message.from(user_content)
  end

  def self.stream_to_stdout(stream : Crig::MultiTurnStreamingResult(R), io : IO = STDOUT) : Crig::PromptResponse forall R
    final_res = Crig::PromptResponse.empty
    io.print("Response: ")
    stream.items.each do |content|
      case content.kind
      in .stream_assistant_item?
        if assistant_item = content.assistant_item
          case assistant_item.kind
          in .text?
            if text = assistant_item.text
              io.print(text.text)
              io.flush
            end
          in .tool_call?
          in .tool_call_delta?
          in .reasoning?
            if reasoning = assistant_item.reasoning
              io.print(reasoning.display_text)
              io.flush
            end
          in .reasoning_delta?
          in .unknown?
          in .final?
          end
        end
      in .tool_execution_committed?
      in .stream_user_item?
      in .completion_call?
      in .final_response?
        final_res = content.final_response || final_res
      end
    end

    final_res
  end
end
