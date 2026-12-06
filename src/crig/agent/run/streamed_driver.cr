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
    getter choice : Array(Completion::AssistantContent)
    getter usage : Completion::Usage
    getter metadata : Completion::ResponseMetadata?

    def initialize(
      @kind : Kind,
      @choice : Array(Completion::AssistantContent) = [] of Completion::AssistantContent,
      @usage : Completion::Usage = Completion::Usage.new,
      @metadata : Completion::ResponseMetadata? = nil,
    )
    end

    def self.committed(
      choice : Array(Completion::AssistantContent),
      usage : Completion::Usage,
      metadata : Completion::ResponseMetadata?,
    ) : self
      new(Kind::Committed, choice, usage, metadata)
    end

    def self.recovered(
      choice : Array(Completion::AssistantContent),
      usage : Completion::Usage,
      metadata : Completion::ResponseMetadata?,
    ) : self
      new(Kind::Recovered, choice, usage, metadata)
    end

    def self.abandoned(usage : Completion::Usage? = nil) : self
      new(Kind::Abandoned, usage: usage || Completion::Usage.new)
    end
  end

  # Drives one streamed model turn through a sans-IO `StreamedTurnAssembler`
  # (upstream `StreamingTurnSource::run_model_turn`): every item updates the
  # assembly and is forwarded to the consumer, text and reasoning are observed
  # as they arrive, and an invalid tool call is resolved through the run's
  # recovery before it can enter the turn. A validated call's held items are
  # released when it ends, never fragment by fragment.
  #
  # The stream it consumes is whatever the model returned from `stream`, so the
  # only contract is `next_item`, `partial` and `finish`.
  class StreamedTurnDriver
    alias Item = Streaming::Item(Streaming::StreamEvent)
    alias Event = Streaming::StreamEvent

    # The item each disallowed call held back, by its part, until its end
    # resolves the call (upstream `held`).
    alias Held = Hash(Int32, Array(Event))

    def initialize(
      @run : AgentRun,
      @assembler : StreamedTurnAssembler,
      @emit : Proc(DriveItem, Nil),
      @on_text : Proc(String, String, Nil),
      @on_reasoning_delta : Proc(ReasoningDelta, Nil),
      @on_tool_call_delta : Proc(Streaming::Part, String, String, String, Nil),
      @resolve_invalid : Proc(PartialStreamedTurn, StreamedInvalidToolCall, StreamedResolution),
    )
      @ended = false
      @recovered = false
    end

    # Consume a reply the driver can iterate. A malformed tool call raised by
    # the reply itself still takes the same recovery seam as an unknown name.
    def drive(stream) : StreamedTurnOutcome
      held = Held.new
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
        outcome = process(stream, events, item, held)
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
      held = Held.new
      outcome = process(EndedReply.new, @assembler.surface_malformed_input(detail), nil, held)
      return outcome if outcome

      finish_turn(EndedReply.new)
    end

    # Apply one item's events in order. A repaired call's events join the queue,
    # so its release is handled like any other call's end.
    private def process(stream, events : Array(StreamedTurnEvent), item : Item?, held : Held) : StreamedTurnOutcome?
      queue = events.dup
      while event = queue.shift?
        case event.kind
        in .emit_ingested?
          emit_ingested(item) if item
        in .emit_tool_call_delta?
          emit_arguments(item) if item
        in .hold_tool_call?
          hold(item, held) if item
        in .emit_tool_call?
          if call = event.call
            emit_tool_call(call, item, held)
          end
        in .invalid_tool_call?
          if invalid = event.invalid_tool_call
            outcome = resolve(stream, invalid, queue, item, held)
            return outcome if outcome
          end
        end
      end
      nil
    end

    # Text and reasoning are observed before the item reaches the consumer, so
    # a stopping observation leaves nothing of the fragment on the stream.
    private def emit_ingested(item : Item) : Nil
      if event = item.event
        case event.event
        in .text?
          @on_text.call(event.text || "", @assembler.aggregated_text)
        in .reasoning?
          part = event.part.index
          @on_reasoning_delta.call(ReasoningDelta.new(
            event.part, event.text || "", @assembler.aggregated_reasoning(part)))
        in .start?, .arguments?, .end?
          # A call's own items wait for its validated end.
        end
      end
      @emit.call(item)
    end

    # One argument fragment of a call to an allowed tool, observed before it
    # reaches the consumer.
    private def emit_arguments(item : Item) : Nil
      event = item.event || return
      name = @assembler.streaming_tool_name(event.part.index) || return
      @on_tool_call_delta.call(event.part, name, event.json || "", @assembler.aggregated_arguments(event.part.index))
      @emit.call(item)
    end

    private def hold(item : Item, held : Held) : Nil
      event = item.event || return
      (held[event.part.index] ||= [] of Event) << event
    end

    # Forward the held items of the call that just ended, then its end carrying
    # the validated call (under a repaired name, when the turn accepted one).
    private def emit_tool_call(call : Completion::ToolCall, item : Item?, held : Held) : Nil
      end_part = item.try(&.event).try { |event| event.event.end? ? event.part.index : nil }
      replay = end_part.try { |part| held.delete(part) } || [] of Event

      aggregated = String.new
      replay.each do |event|
        if event.event.start?
          # A repaired call's held start streams under its replacement name.
          event = Event.start(event.part, Streaming::PartKind::ToolCall, call.function.name)
        elsif event.event.arguments?
          aggregated += event.json || ""
          @on_tool_call_delta.call(event.part, call.function.name.to_s, event.json || "", aggregated)
        end
        @emit.call(Item.event(event))
      end

      if part = end_part
        content = Completion::AssistantContent.new(
          Completion::AssistantContent::Kind::ToolCall, tool_call: call)
        @emit.call(Item.event(Event.ended(Streaming::Part.of(part), content)))
      end
    end

    private def resolve(
      stream,
      invalid : StreamedInvalidToolCall,
      queue : Array(StreamedTurnEvent),
      item : Item?,
      held : Held,
    ) : StreamedTurnOutcome?
      # The partial turn carries what the reply folded so far, including the
      # call under inspection.
      partial = @assembler.partial_turn(stream.partial)
      resolution = @resolve_invalid.call(partial, invalid)
      case resolution.kind
      in .ignored?
        @assembler.resolve_pending_invalid(resolution)
        if event = item.try(&.event)
          held.delete(event.part.index)
        end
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
          @emit.call(StreamToolResult.new(tool_result.name.to_s, text, tool_result.call.wire))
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

      choice = turn.choice
      if @recovered
        StreamedTurnOutcome.recovered(choice, response.usage, metadata)
      else
        StreamedTurnOutcome.committed(choice, response.usage, metadata)
      end
    end

    # A reply that already ended with the malformed call's error: nothing is
    # left to read, and no terminal record can be folded (upstream
    # `Streamed::finish` on a reply the provider cut short).
    private struct EndedReply
      def next_item : Crig::Streaming::Item(Crig::Streaming::StreamEvent)?
        nil
      end

      def partial : Crig::Completion::CompletionResponse(JSON::Any)
        Crig::Operation::Completion.relayed_response([] of Crig::Completion::AssistantContent)
      end

      def finish : Crig::Completion::CompletionResponse(String)
        raise Crig::ProviderError.truncated
      end
    end
  end
end
