require "./streamed"

module Crig
  # What one streamed model turn left for the runner (upstream
  # `ModelTurnDecision`, plus the abandoned-turn exit of
  # `StreamingTurnSource::run_model_turn`).
  struct StreamedTurnOutcome
    enum Kind
      # The turn was committed to the run; the model-turn hooks still decide
      # whether it advances, is retried, or stops the run.
      Committed
      # A repaired call committed the turn. Upstream treats it as a recovered
      # turn: neither the response hook nor `ModelTurnFinished` fires for it.
      Recovered
      # The turn was rolled back and abandoned: the run already holds the
      # corrective messages and is preparing its next request.
      Abandoned
    end

    getter kind : Kind
    getter message_id : String?
    getter choice : Array(Completion::AssistantContent)
    getter usage : Completion::Usage
    getter metadata : Completion::ResponseMetadata?

    def initialize(
      @kind : Kind,
      @message_id : String? = nil,
      @choice : Array(Completion::AssistantContent) = [] of Completion::AssistantContent,
      @usage : Completion::Usage = Completion::Usage.new,
      @metadata : Completion::ResponseMetadata? = nil,
    )
    end

    def self.committed(
      message_id : String?,
      choice : Array(Completion::AssistantContent),
      usage : Completion::Usage,
      metadata : Completion::ResponseMetadata?,
    ) : self
      new(Kind::Committed, message_id, choice, usage, metadata)
    end

    def self.recovered(
      message_id : String?,
      choice : Array(Completion::AssistantContent),
      usage : Completion::Usage,
      metadata : Completion::ResponseMetadata?,
    ) : self
      new(Kind::Recovered, message_id, choice, usage, metadata)
    end

    def self.abandoned(usage : Completion::Usage? = nil) : self
      new(Kind::Abandoned, usage: usage || Completion::Usage.new)
    end
  end

  # Drives one streamed model turn through a sans-IO `StreamedTurnAssembler`
  # (upstream `StreamingTurnSource::run_model_turn`): every item updates the
  # assembly, text and reasoning are observed as they arrive, and an invalid
  # tool call is resolved through the run's recovery before it can enter the
  # turn. A validated call is released once its arguments are whole, never
  # fragment by fragment.
  #
  # The stream it consumes is whatever the model returned from `stream`, so the
  # only contract is `next_item`, `message_id` and `finish`.
  class StreamedTurnDriver
    def initialize(
      @run : AgentRun,
      @assembler : StreamedTurnAssembler,
      @emit : Proc(DriveItem, Nil),
      @on_text : Proc(String, String, Nil),
      @on_reasoning_delta : Proc(ReasoningDelta, Nil),
      @on_tool_call_delta : Proc(StreamToolCallDelta, Nil),
      @resolve_invalid : Proc(PartialStreamedTurn, StreamedInvalidToolCall, StreamedResolution),
    )
      @native_protocol = false
      @ended = false
      @recovered = false
    end

    # Consume a reply the driver can iterate. A malformed tool call raised by
    # the reply itself still takes the same recovery seam as an unknown name.
    def drive(stream) : StreamedTurnOutcome
      loop do
        item = nil
        begin
          item = stream.next_item
          break unless item
          events = @assembler.ingest(item)
        rescue error : Crig::ProviderError
          # The reply ended with the call's parse failure: nothing after it is
          # readable, so this is the turn's last event set.
          detail = error.malformed_input
          raise error unless detail
          @ended = true
          events = @assembler.surface_malformed_input(detail)
        end
        outcome = process(stream, events, item)
        return outcome if outcome
        break if @ended
      end
      finish_turn(stream)
    end

    # A canonical model may fail before handing back a stream. An `Ignored`
    # resolution has nothing left to read and
    # no terminal record to fold, so it fails the way upstream's `finish` does
    # on a reply the provider cut short.
    def drive_malformed(detail : Crig::Operation::MalformedToolInput) : StreamedTurnOutcome
      @ended = true
      outcome = process(EndedReply.new, @assembler.surface_malformed_input(detail), nil)
      return outcome if outcome

      finish_turn(EndedReply.new)
    end

    # Apply one item's events in order. A repaired call's events join the queue,
    # so its release is handled like any other call's end.
    private def process(stream, events : Array(StreamedTurnEvent), item) : StreamedTurnOutcome?
      queue = events.dup
      while event = queue.shift?
        case event.kind
        in .emit_ingested?
          emit_ingested(item) if item
        in .emit_tool_call?
          if call = event.call
            emit_tool_call(call)
          end
        in .invalid_tool_call?
          if invalid = event.invalid_tool_call
            outcome = resolve(stream, invalid, queue)
            return outcome if outcome
          end
        in .emit_tool_call_delta?
          emit_native_arguments(item) if item
        in .completed?
        end
      end
      nil
    end

    # Text and reasoning are observed before they are forwarded, so a stopping
    # observation leaves nothing of the fragment on the stream.
    private def emit_ingested(item) : Nil
      return unless item
      case item.kind
      in .text?
        text = item.message || ""
        return if text.empty?

        @on_text.call(text, @assembler.aggregated_text)
        @emit.call(StreamTextDelta.new(text, @assembler.aggregated_text))
      in .reasoning_delta?
        delta = item.reasoning_delta || ""
        return if delta.empty?

        id = item.reasoning_id
        correlator = @assembler.reasoning_correlator(id)
        aggregated = @assembler.aggregated_reasoning(id)
        @on_reasoning_delta.call(ReasoningDelta.new(correlator, id, delta, aggregated))
        @emit.call(StreamReasoningDelta.new(delta, aggregated, correlator))
      in .reasoning?
        if reasoning = item.reasoning
          id = item.reasoning_id
          unless @assembler.reasoning_deltas.has_key?(id)
            text = reasoning.text
            unless text.empty?
              correlator = @assembler.reasoning_correlator(id)
              @on_reasoning_delta.call(ReasoningDelta.new(correlator, id, text, text))
              @emit.call(StreamReasoningDelta.new(text, text, correlator))
            end
          end
        end
      in .tool_call_delta?, .tool_call?, .final?, .unknown?
        # Reasoning that arrived whole is assembled, not streamed; a call's
        # fragments wait for its validated end.
      end
    end

    private def emit_ingested(item : Streaming::Item(Streaming::StreamEvent)) : Nil
      @native_protocol = true
      if payload = item.unknown
        @emit.call(StreamUnknown.new(payload))
      end
      event = item.event
      return unless event
      if event.event.text? && (text = event.text)
        @on_text.call(text, @assembler.aggregated_text)
        @emit.call(StreamTextDelta.new(text, @assembler.aggregated_text))
      elsif event.event.reasoning? && (text = event.text)
        id = event.part.index.to_s
        aggregated = @assembler.aggregated_reasoning(id)
        @on_reasoning_delta.call(ReasoningDelta.new(id, id, text, aggregated))
        @emit.call(StreamReasoningDelta.new(text, aggregated, id))
      end
    end

    private def emit_native_arguments(item : Streaming::Item(Streaming::StreamEvent)) : Nil
      event = item.event || return
      part = event.part.index
      name = @assembler.streaming_tool_name(part) || return
      delta = StreamToolCallDelta.new(part.to_s, name, event.json || "")
      @on_tool_call_delta.call(delta)
      @emit.call(delta)
    end

    private def emit_native_arguments(item) : Nil
    end

    # Core events already delivered their argument fragments. Canonical model
    # streams announce whole arguments once; both release the validated call.
    private def emit_tool_call(call : Completion::ToolCall) : Nil
      unless @native_protocol
        delta = StreamToolCallDelta.new(call.id.wire, call.function.name, call.function.arguments.to_json, call.id.provider.try(&.as_str))
        @on_tool_call_delta.call(delta)
        @emit.call(delta)
      end
      @emit.call(StreamToolCall.new(call))
    end

    private def resolve(
      stream,
      invalid : StreamedInvalidToolCall,
      queue : Array(StreamedTurnEvent),
    ) : StreamedTurnOutcome?
      # The partial turn carries the id the reply reported so far, as upstream
      # reads it at the rejected call.
      partial = if stream.responds_to?(:partial)
                  @assembler.partial_turn(stream.partial)
                else
                  @assembler.partial_turn(stream.message_id)
                end
      resolution = @resolve_invalid.call(partial, invalid)
      case resolution.kind
      in .ignored?
        @assembler.resolve_pending_invalid(resolution)
        nil
      in .repaired?
        @recovered = true
        queue.concat(@assembler.resolve_pending_invalid(resolution))
        nil
      in .turn_abandoned?
        abandon(stream, resolution)
      end
    end

    private def abandon(stream, resolution : StreamedResolution) : StreamedTurnOutcome
      @assembler.resolve_pending_invalid(resolution)
      # An abandoned reply still reports its usage when it ended normally; one
      # that already ended with the rejected call's error has none to record.
      usage = nil.as(Completion::Usage?)
      unless @ended
        response = stream.finish
        usage = response.usage
        call = @run.record_streamed_completion_call(usage, response.metadata)
        @emit.call(StreamCompletionCall.new(call))
      end
      if skipped = resolution.skipped_tool_result
        if tool_result = skipped.tool_result
          text = tool_result.content.first?.try(&.text).try(&.text) || ""
          @emit.call(StreamToolResult.new(tool_result.name, text, tool_result.call.wire))
        end
      end
      StreamedTurnOutcome.abandoned(usage)
    end

    # The reply's end: the response a unary `call` would have returned for it.
    private def finish_turn(stream) : StreamedTurnOutcome
      response = stream.finish
      call = @run.record_streamed_completion_call(response.usage, response.metadata)
      @emit.call(StreamCompletionCall.new(call))
      turn = @assembler.finish(response)
      metadata = response.metadata
      @run.streamed_turn(turn, response_metadata: metadata, recovered: @recovered)

      choice = turn.choice.to_a
      if @recovered
        StreamedTurnOutcome.recovered(turn.message_id, choice, response.usage, metadata)
      else
        StreamedTurnOutcome.committed(turn.message_id, choice, response.usage, metadata)
      end
    end

    # A reply that already ended with the malformed call's error: nothing is
    # left to read, and no terminal record can be folded (upstream
    # `Streamed::finish` on a reply the provider cut short).
    private struct EndedReply
      def next_item : Crig::StreamedAssistantContent(String)?
        nil
      end

      def message_id : String?
        nil
      end

      def finish : Crig::Completion::CompletionResponse(String)
        raise Crig::ProviderError.truncated
      end
    end
  end
end
