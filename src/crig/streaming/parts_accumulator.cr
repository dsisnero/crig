module Crig
  # Result of a tool-input end that produced a complete call. The public
  # correlator is stable from its first delta through its completion.
  struct CompletedStreamingToolCall
    getter tool_call : Completion::ToolCall
    getter internal_call_id : String

    def initialize(@tool_call : Completion::ToolCall, @internal_call_id : String)
    end
  end

  # Canonical lifecycle accumulator shared by normalized stream adapters.
  # It records arrival order once, mutates open entities in place, and makes
  # end events idempotent.
  class PartsAccumulator
    @parts = [] of Completion::AssistantContent
    @text_ids = {} of StreamPartId => Int32
    @active_text : StreamPartId?
    @pending_text : StreamPartId?
    @minted_text = SyntheticIds.text
    @reasoning_ids = {} of StreamPartId => Int32
    @open_reasoning = Set(StreamPartId).new
    @finished_reasoning = Set(StreamPartId).new
    @tool_inputs = {} of StreamPartId => ToolInput
    @finished_tools = Set(StreamPartId).new

    private class ToolInput
      getter internal_call_id : String
      property name : String
      property arguments : String?

      def initialize(@internal_call_id : String, @name : String = "", @arguments : String? = nil)
      end
    end

    def text_delta(text : String) : Nil
      index = ensure_text
      existing = @parts[index].text || return
      @parts[index] = Completion::AssistantContent.text("#{existing.text}#{text}", existing.additional_params)
    end

    def text_start(id : StreamPartId, additional_params : JSON::Any? = nil) : Nil
      if @text_ids.has_key?(id)
        @active_text = id
        @pending_text = nil
      else
        @active_text = nil
        @pending_text = id
      end
      text_additional_params(additional_params) if additional_params
    end

    def text_end(id : StreamPartId) : Nil
      @active_text = nil if @active_text == id
      @pending_text = nil if @pending_text == id
    end

    def text_additional_params(params : JSON::Any) : Nil
      apply_text_params(ensure_text, params)
    end

    # Merge params into the text part named by `id`, so a driver can attach
    # extras after the part has ended (upstream `Out::text_params(part,
    # params)`). An unknown id is ignored: there is no part to carry them.
    def text_additional_params(id : StreamPartId, params : JSON::Any) : Nil
      index = @text_ids[id]?
      return unless index
      apply_text_params(index, params)
    end

    private def apply_text_params(index : Int32, params : JSON::Any) : Nil
      existing = @parts[index].text || return
      merged = if current = existing.additional_params
                 Crig::JSONUtils.merge_text_additional_params(current, params)
                 current
               else
                 # Keep the part's own copy: the caller's object may also be a
                 # part elsewhere, and a later merge into one must not mutate
                 # the other.
                 JSON.parse(params.to_json)
               end
      @parts[index] = Completion::AssistantContent.text(existing.text, merged)
    end

    def reasoning_delta(id : StreamPartId, provider_id : WireId?, text : String) : Nil
      if index = @reasoning_ids[id]?
        if @open_reasoning.includes?(id)
          append_reasoning(index, text)
          return
        end
      end
      @active_text = nil
      @finished_reasoning.delete(id)
      @parts << Completion::AssistantContent.new(
        Completion::AssistantContent::Kind::Reasoning,
        reasoning: Completion::Reasoning.new([Completion::ReasoningContent.text(text)], provider_id.try(&.as_str)),
      )
      index = @parts.size - 1
      @reasoning_ids[id] = index
      @open_reasoning << id
    end

    def reasoning_start(id : StreamPartId, provider_id : WireId? = nil) : Bool
      return false if @open_reasoning.includes?(id)
      reasoning_delta(id, provider_id, "")
      true
    end

    def reasoning_end(id : StreamPartId) : Completion::Reasoning?
      return if @finished_reasoning.includes?(id)
      @open_reasoning.delete(id)
      @finished_reasoning << id
      @reasoning_ids[id]?.try { |index| @parts[index].reasoning }
    end

    def reasoning_whole(id : StreamPartId, reasoning : Completion::Reasoning) : Completion::Reasoning
      @active_text = nil
      @open_reasoning.delete(id)
      @finished_reasoning << id
      @parts << Completion::AssistantContent.new(Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
      @reasoning_ids[id] = @parts.size - 1
      reasoning
    end

    def tool_call_whole(id : StreamPartId, tool_call : Completion::ToolCall) : String
      if input = @tool_inputs.delete(id)
        @finished_tools << id
        @active_text = nil
        @parts << Completion::AssistantContent.new(Completion::AssistantContent::Kind::ToolCall, tool_call: tool_call)
        return input.internal_call_id
      end
      @finished_tools << id
      @active_text = nil
      @parts << Completion::AssistantContent.new(Completion::AssistantContent::Kind::ToolCall, tool_call: tool_call)
      Crig.generate_id
    end

    def tool_name_delta(id : StreamPartId, name : String) : String
      input = tool_input(id)
      input.name = name unless name.empty?
      input.internal_call_id
    end

    def tool_arguments_delta(id : StreamPartId, fragment : String) : String
      input = tool_input(id)
      existing = input.arguments
      input.arguments = existing ? "#{existing}#{fragment}" : fragment
      input.internal_call_id
    end

    def tool_input_end(end_event : ToolInputEnd) : CompletedStreamingToolCall?
      return if @finished_tools.includes?(end_event.id)
      input = @tool_inputs.delete(end_event.id)
      name = end_event.name.presence || input.try(&.name) || ""
      if name.empty?
        @finished_tools << end_event.id unless end_event.on_unparseable.keep?
        return
      end

      arguments = end_event.arguments || parse_tool_arguments(input.try(&.arguments), end_event, name)
      return unless arguments

      @finished_tools << end_event.id
      @active_text = nil
      durable_id = end_event.tool_id.try(&.as_str) || end_event.id.wire_value? || ""
      provider = end_event.call_id.try { |call_id| Completion::ProviderCallId.new(call_id) }
      call = Completion::ToolCall.new(
        durable_id,
        Completion::ToolFunction.new(name, arguments),
        end_event.signature,
        end_event.additional_params,
        provider: provider,
      )
      @parts << Completion::AssistantContent.new(Completion::AssistantContent::Kind::ToolCall, tool_call: call)
      CompletedStreamingToolCall.new(call, input.try(&.internal_call_id) || Crig.generate_id)
    end

    def finish : Array(Completion::AssistantContent)
      result = @parts.reject do |part|
        part.kind.text? && part.text.try { |text| text.text.empty? && text.additional_params.nil? }
      end
      @parts = [] of Completion::AssistantContent
      @text_ids.clear
      @active_text = nil
      @pending_text = nil
      @reasoning_ids.clear
      @open_reasoning.clear
      @finished_reasoning.clear
      @tool_inputs.clear
      @finished_tools.clear
      result
    end

    def snapshot : Array(Completion::AssistantContent)
      @parts.dup
    end

    private def ensure_text : Int32
      if id = @active_text
        if index = @text_ids[id]?
          return index
        end
      end
      id = @pending_text || @minted_text.mint
      @pending_text = nil
      @active_text = id
      @parts << Completion::AssistantContent.text("")
      index = @parts.size - 1
      @text_ids[id] = index
      index
    end

    private def append_reasoning(index : Int32, text : String) : Nil
      reasoning = @parts[index].reasoning || return
      content = reasoning.content.dup
      if last = content.last?
        if last.kind.text?
          content[-1] = Completion::ReasoningContent.text("#{last.text}#{text}", last.signature)
        else
          content << Completion::ReasoningContent.text(text)
        end
      else
        content << Completion::ReasoningContent.text(text)
      end
      @parts[index] = Completion::AssistantContent.new(Completion::AssistantContent::Kind::Reasoning, reasoning: Completion::Reasoning.new(content, reasoning.id))
    end

    private def tool_input(id : StreamPartId) : ToolInput
      @finished_tools.delete(id)
      @tool_inputs[id] ||= ToolInput.new(Crig.generate_id)
    end

    # The call id a streamed tool call answers with: the provider's own, else
    # the wire id the frames named it by.
    private def tool_call_id(end_event : ToolInputEnd) : String
      end_event.call_id.presence || end_event.tool_id.try(&.as_str) || end_event.id.wire_value? || ""
    end

    private def parse_tool_arguments(value : String?, end_event : ToolInputEnd, tool_name : String) : JSON::Any?
      return JSON.parse("{}") unless value
      JSON.parse(value)
    rescue error : JSON::ParseException
      case end_event.on_unparseable
      when .drop?, .keep? then nil
      when .empty_object? then JSON.parse("{}")
      when .error?
        # The call the provider declared complete cannot be assembled: the
        # same failure the writer raises, carrying what the call was
        # (upstream `ProviderError::MalformedToolInput`, #2538).
        raise ProviderError.malformed_tool_input(
          Operation::MalformedToolInput.new(
            tool_name,
            tool_call_id(end_event),
            value || "",
            error.message || "invalid JSON",
          ),
        )
      end
    end
  end
end
