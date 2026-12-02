module Crig
  # The indexed runtime protocol shares validation with canonical model streams;
  # final content always comes from the response folded by the stream.
  class StreamedTurnAssembler
    @native_calls = {} of Int32 => {String?, Bool, String}

    def streaming_tool_name(part : Int32) : String?
      @native_calls[part]?.try(&.[0])
    end

    def aggregated_arguments(part : Int32) : String
      @native_calls[part]?.try(&.[2]) || ""
    end

    def ingest(item : Streaming::Item(Streaming::StreamEvent)) : Array(StreamedTurnEvent)
      raise ProviderError.response("streamed turn ingested while an invalid tool call awaits resolution") if @pending_invalid
      event = item.event
      return [StreamedTurnEvent.emit_ingested] unless event
      part = event.part.index
      case event.event
      in .text?
        @text += event.text || ""
        [StreamedTurnEvent.emit_ingested]
      in .reasoning?
        id = part.to_s
        @reasoning_deltas[id] = aggregated_reasoning(id) + (event.text || "")
        [StreamedTurnEvent.emit_ingested]
      in .start?
        if event.part_kind.try(&.tool_call?)
          name = event.tool_name
          @native_calls[part] = {name, !!name.try { |value| @allowed_tool_names.includes?(value) }, ""}
        end
        [StreamedTurnEvent.emit_ingested]
      in .arguments?
        name, live, text = @native_calls[part]? || {nil, false, ""}
        @native_calls[part] = {name, live, text + (event.json || "")}
        live ? [StreamedTurnEvent.new(StreamedTurnEventKind::EmitToolCallDelta)] : [] of StreamedTurnEvent
      in .end?
        if call = event.content.try(&.tool_call)
          @native_calls.delete(part)
          ingest(StreamedAssistantContent(JSON::Any).tool_call(call, part.to_s))
        else
          [StreamedTurnEvent.emit_ingested]
        end
      end
    end

    def partial_turn(response : Completion::CompletionResponse) : PartialStreamedTurn
      PartialStreamedTurn.new(
        pending_tool_calls: @pending_tool_calls.map(&.[0]),
        head: response.continued([] of Completion::AssistantContent),
        content: response.choice,
      )
    end

    def finish(response : Completion::CompletionResponse) : StreamedTurn
      turn = assembled_turn(response.message_id, response.choice)
      StreamedTurn.new(turn.message_id, turn.choice, turn.executable_tool_names, turn.allowed_tool_names, turn.internal_call_ids, response.head)
    end
  end
end
