require "log"

module Crig
  # Sans-IO accumulator that assembles one streamed model turn (upstream
  # `run::streamed::StreamedTurnAssembler`): it reads the provider's core
  # `Item(StreamEvent)` items, reports what the driver must forward, and folds
  # the turn's calls, text and reasoning.
  #
  # Drivers must resolve a surfaced invalid call before ingesting more items.
  class StreamedTurnAssembler
    # A tool call still streaming: the tool it named as it started, whether its
    # items stream live, and its argument text so far.
    private struct OpenCall
      getter name : String?
      # ameba:disable Naming/QueryBoolMethods
      getter live : Bool
      # ameba:enable Naming/QueryBoolMethods
      getter arguments : String

      def initialize(@name : String?, @live : Bool, @arguments : String)
      end
    end

    # A complete tool call with a disallowed name, awaiting resolution.
    struct PendingInvalid
      getter tool_call : Completion::ToolCall

      def initialize(@tool_call : Completion::ToolCall)
      end
    end

    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter text : String
    # Reasoning text per part, by the part's position.
    getter reasoning : Hash(Int32, String)
    getter pending_tool_calls : Array(Completion::ToolCall)
    getter pending_invalid : PendingInvalid?
    # Calls an `Ignored` resolution dropped: the reply's own response still
    # carries them, and `finish` leaves them out.
    getter ignored_call_ids : Array(Completion::CallId)
    # Calls a `Repaired` resolution renamed, applied to the reply's response at
    # `finish`.
    getter repaired_calls : Array(Tuple(Completion::CallId, String))
    # Replayed assistant blocks excluded from assembly this turn (upstream
    # `excluded_assistant_content`): counted per item, surfaced as one warning
    # by the turn's end.
    getter excluded_assistant_content : Int32

    @open_calls = {} of Int32 => OpenCall

    def initialize(@executable_tool_names : Set(String), @allowed_tool_names : Set(String))
      @text = ""
      @reasoning = {} of Int32 => String
      @pending_tool_calls = [] of Completion::ToolCall
      @pending_invalid = nil
      @ignored_call_ids = [] of Completion::CallId
      @repaired_calls = [] of Tuple(Completion::CallId, String)
      @excluded_assistant_content = 0
    end

    # Aggregated assistant text streamed so far this turn.
    def aggregated_text : String
      @text
    end

    # The reasoning text accumulated so far for the part at `index`
    # (upstream `aggregated_reasoning`).
    def aggregated_reasoning(index : Int32) : String
      @reasoning[index]? || ""
    end

    # The argument text the streaming call at `index` sent so far.
    def aggregated_arguments(index : Int32) : String
      @open_calls[index]?.try(&.arguments) || ""
    end

    # The tool the streaming call at `index` named as it started.
    def streaming_tool_name(index : Int32) : String?
      @open_calls[index]?.try(&.name)
    end

    # Ingest one provider stream item and return what the driver must do.
    # ameba:disable Metrics/CyclomaticComplexity
    def ingest(item : Streaming::Item(Streaming::StreamEvent)) : Array(StreamedTurnEvent)
      if @pending_invalid
        raise ProviderError.response("streamed turn ingested while an invalid tool call awaits resolution")
      end

      event = item.event
      unless event
        # Unknown items have no assistant-content representation. A payload
        # that is a replayed assistant block loses transcript content, which
        # the turn's end reports once.
        if (payload = item.unknown) && StreamedTurnAssembler.unknown_payload_loses_assistant_content?(payload.value)
          @excluded_assistant_content += 1
        end
        return [StreamedTurnEvent.emit_ingested]
      end

      part = event.part.index
      case event.event
      in .text?
        @text += event.text || ""
        [StreamedTurnEvent.emit_ingested]
      in .reasoning?
        @reasoning[part] = aggregated_reasoning(part) + (event.text || "")
        [StreamedTurnEvent.emit_ingested]
      in .start?
        if event.part_kind.try(&.tool_call?)
          name = event.tool_name
          live = !!name.try { |value| @allowed_tool_names.includes?(value.to_s) }
          @open_calls[part] = OpenCall.new(name.try(&.to_s), live, "")
          [live ? StreamedTurnEvent.emit_ingested : StreamedTurnEvent.new(StreamedTurnEventKind::HoldToolCall)]
        else
          [StreamedTurnEvent.emit_ingested]
        end
      in .arguments?
        call = @open_calls[part]? || OpenCall.new(nil, false, "")
        @open_calls[part] = OpenCall.new(call.name, call.live, call.arguments + (event.json || ""))
        [call.live ? StreamedTurnEvent.new(StreamedTurnEventKind::EmitToolCallDelta) : StreamedTurnEvent.new(StreamedTurnEventKind::HoldToolCall)]
      in .end?
        @open_calls.delete(part)
        if call = event.content.try(&.tool_call)
          unless @allowed_tool_names.includes?(call.function.name.to_s)
            return [surface_invalid_call(call, call.function.arguments.to_json)]
          end
          @pending_tool_calls << call
          [StreamedTurnEvent.emit_tool_call(call)]
        else
          [StreamedTurnEvent.emit_ingested]
        end
      end
    end

    # ameba:enable Metrics/CyclomaticComplexity

    # Surface a call whose arguments were not JSON, the error that ended the
    # reply, for resolution (upstream
    # `StreamedTurnAssembler::surface_malformed_input`, #2447). Raw argument
    # text and call identity are retained alongside the readable object prefix.
    def surface_malformed_input(detail : Crig::Operation::MalformedToolInput) : Array(StreamedTurnEvent)
      return [] of StreamedTurnEvent if detail.tool_name.empty?

      tool_call = Completion::ToolCall.from_wire(
        detail.call_id,
        Completion::ToolFunction.parse(detail.tool_name, detail.raw),
      )
      @pending_invalid = PendingInvalid.new(tool_call)
      [StreamedTurnEvent.invalid_tool_call(StreamedInvalidToolCall.new(
        tool_call: tool_call,
        args: detail.raw,
        executable_tool_names: @executable_tool_names,
        allowed_tool_names: @allowed_tool_names,
        reason: InvalidToolCallReason.malformed_arguments(detail.detail),
      ))]
    end

    # Surface a complete call naming a tool the turn does not allow, and hold
    # it for resolution (upstream `surface_invalid_call`).
    private def surface_invalid_call(call : Completion::ToolCall, args : String?) : StreamedTurnEvent
      @pending_invalid = PendingInvalid.new(call)
      StreamedTurnEvent.invalid_tool_call(StreamedInvalidToolCall.new(
        tool_call: call,
        args: args,
        executable_tool_names: @executable_tool_names,
        allowed_tool_names: @allowed_tool_names,
      ))
    end

    # Snapshot of the turn so far, for diagnostics and rollback messages
    # (upstream `StreamedTurnAssembler::partial_turn`): the partial reply the
    # stream folded so far, plus the calls the turn already validated.
    def partial_turn(response : Completion::CompletionResponse) : PartialStreamedTurn
      PartialStreamedTurn.new(
        pending_tool_calls: @pending_tool_calls.dup,
        head: response.continued([] of Completion::AssistantContent),
        content: response.choice,
      )
    end

    # Apply the run's resolution for the invalid tool call surfaced by the last
    # `InvalidToolCall` event (upstream
    # `StreamedTurnAssembler::resolve_pending_invalid`). A repaired call is
    # released under its new name; an abandoned turn drops the call, and so
    # does an ignored one, which leaves the turn to go on without it.
    def resolve_pending_invalid(resolution : StreamedResolution) : Array(StreamedTurnEvent)
      pending = @pending_invalid
      return [] of StreamedTurnEvent unless pending
      @pending_invalid = nil

      case resolution.kind
      in .repaired?
        tool_call = pending.tool_call
        if name = resolution.tool_name
          @repaired_calls << {tool_call.id, name}
          function = tool_call.function
          function.name = name
          tool_call.function = function
        end
        @pending_tool_calls << tool_call
        [StreamedTurnEvent.emit_tool_call(tool_call)]
      in .ignored?
        @ignored_call_ids << pending.tool_call.id
        [] of StreamedTurnEvent
      in .turn_abandoned?
        [] of StreamedTurnEvent
      end
    end

    # Assemble the completed turn from the response the stream folded into: its
    # choice in start order, with the calls this turn ignored left out and the
    # ones it repaired renamed (upstream `StreamedTurnAssembler::finish`).
    def finish(response : Completion::CompletionResponse) : StreamedTurn
      # A replayed assistant block excluded from assembly loses transcript
      # content; upstream warns when the assembler is dropped, which Crystal
      # has no hook for, so the turn's end reports it (documented divergence).
      if @excluded_assistant_content > 0
        Log.warn do
          "stream items matching the tagged assistant-content serialization were " \
          "excluded from the assembled assistant message — replayed assistant " \
          "blocks are not stream-item shapes, and their content is lost from " \
          "assembled history (excluded=#{@excluded_assistant_content})"
        end
      end

      choice = response.choice.reject do |content|
        tool_call = content.tool_call
        tool_call && @ignored_call_ids.includes?(tool_call.id)
      end.map do |content|
        call = content.tool_call
        if call && (repaired = @repaired_calls.find { |(id, _)| id == call.id })
          function = call.function
          function.name = repaired[1]
          call.function = function
          Completion::AssistantContent.new(Completion::AssistantContent::Kind::ToolCall, tool_call: call)
        else
          content
        end
      end

      StreamedTurn.new(
        choice: choice,
        executable_tool_names: @executable_tool_names,
        allowed_tool_names: @allowed_tool_names,
        head: response.head,
      )
    end

    # Detect unknown payloads that carry assistant content the assembly would
    # lose: a tagged assistant block, or text with a provider item that did not
    # read (upstream `unknown_payload_loses_assistant_content`).
    def self.unknown_payload_loses_assistant_content?(payload : JSON::Any) : Bool
      begin
        Completion::AssistantContent.from_json(payload.to_json)
        return true
      rescue
        # Not a tagged assistant block; a text carrier may still be one.
      end

      object = payload.as_h?
      return false unless object
      object["text"]?.try(&.as_s?).nil? ? false : object.has_key?("native")
    end
  end
end
