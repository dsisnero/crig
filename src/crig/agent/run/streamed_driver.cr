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
  # only contract is `next_item`, `message_id` and `to_completion_response`.
  class StreamedTurnDriver
    def initialize(
      @run : AgentRun,
      @assembler : StreamedTurnAssembler,
      @emit : Proc(DriveItem, Nil),
      @on_text : Proc(String, String, Nil),
      @on_reasoning_delta : Proc(ReasoningDelta, Nil),
      @on_tool_call_delta : Proc(Completion::ToolCall, Nil),
      @resolve_invalid : Proc(PartialStreamedTurn, StreamedInvalidToolCall, StreamedResolution),
    )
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

    # Finish a reply that already ended with the call's parse failure. The
    # wire drains a reply before it can be iterated, so a wire-driven provider
    # surfaces this error when its stream is opened (documented divergence,
    # `plans/parity.md`). An `Ignored` resolution has nothing left to read and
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
          emit_ingested(item)
        in .emit_tool_call?
          if call = event.call
            emit_tool_call(call)
          end
        in .invalid_tool_call?
          if invalid = event.invalid_tool_call
            outcome = resolve(stream, invalid, queue)
            return outcome if outcome
          end
        in .emit_tool_call_delta?, .completed?
          # A call's fragments are held until it is validated, and this surface
          # has no item for a part that carries no content.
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

        id = item.reasoning.try(&.id)
        correlator = @assembler.reasoning_correlator(id)
        aggregated = @assembler.aggregated_reasoning(id)
        @on_reasoning_delta.call(ReasoningDelta.new(correlator, id, delta, aggregated))
        @emit.call(StreamReasoningDelta.new(delta, aggregated, correlator))
      in .reasoning?, .tool_call_delta?, .tool_call?, .final?, .unknown?
        # Reasoning that arrived whole is assembled, not streamed; a call's
        # fragments wait for its validated end.
      end
    end

    # A validated call streams its whole arguments once, then the call itself,
    # after the delta observation has had its say (upstream forwards the held
    # `Arguments` event, then `End`).
    private def emit_tool_call(call : Completion::ToolCall) : Nil
      @on_tool_call_delta.call(call)
      @emit.call(StreamToolCallDelta.new(call.id, call.function.name, call.function.arguments.to_json))
      @emit.call(StreamToolCall.new(call))
    end

    private def resolve(
      stream,
      invalid : StreamedInvalidToolCall,
      queue : Array(StreamedTurnEvent),
    ) : StreamedTurnOutcome?
      # The partial turn carries the id the reply reported so far, as upstream
      # reads it at the rejected call.
      resolution = @resolve_invalid.call(@assembler.partial_turn(stream.message_id), invalid)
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
        usage = stream.to_completion_response.usage
        @run.record_streamed_completion_call(usage)
      end
      if skipped = resolution.skipped_tool_result
        if tool_result = skipped.tool_result
          text = tool_result.content.first?.try(&.text).try(&.text) || ""
          @emit.call(StreamToolResult.new(tool_result.call, text, tool_result.call))
        end
      end
      StreamedTurnOutcome.abandoned(usage)
    end

    # The reply's end: the response a unary `call` would have returned for it.
    private def finish_turn(stream) : StreamedTurnOutcome
      response = stream.to_completion_response
      @run.record_streamed_completion_call(response.usage)
      turn = @assembler.finish(
        response.message_id,
        OneOrMany(Completion::AssistantContent).many(response.choice))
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

      def to_completion_response : Crig::Completion::CompletionResponse(String)
        raise Crig::ProviderError.truncated
      end
    end
  end
end
