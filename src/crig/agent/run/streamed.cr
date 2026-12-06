require "../../operation/malformed_tool_input"
require "../../transcript"
require "../invalid_tool_call_reason"

module Crig
  # Required driver action after ingesting a stream item (upstream
  # `StreamedTurnEvent`).
  enum StreamedTurnEventKind
    # Forward the ingested item to the consumer as-is.
    EmitIngested
    # Forward the ingested argument fragment of a call to an allowed tool,
    # once the tool-call-delta hooks let it through.
    EmitToolCallDelta
    # Hold the ingested item back: it belongs to a call naming a tool the
    # turn does not allow, which is resolved at its end.
    HoldToolCall
    # Forward the held items of the call that just ended, then its end
    # carrying the validated call.
    EmitToolCall
    # The model emitted an unknown or disallowed tool call.
    InvalidToolCall
  end

  struct StreamedTurnEvent
    getter kind : StreamedTurnEventKind
    getter invalid_tool_call : StreamedInvalidToolCall?
    getter call : Completion::ToolCall?

    def initialize(
      @kind : StreamedTurnEventKind,
      @invalid_tool_call : StreamedInvalidToolCall? = nil,
      @call : Completion::ToolCall? = nil,
    )
    end

    def self.emit_ingested : self
      new(StreamedTurnEventKind::EmitIngested)
    end

    # Forward the validated call that just ended, under the name the turn
    # accepted (a repaired call carries its replacement name).
    def self.emit_tool_call(call : Completion::ToolCall) : self
      new(StreamedTurnEventKind::EmitToolCall, call: call)
    end

    def self.invalid_tool_call(call : StreamedInvalidToolCall) : self
      new(StreamedTurnEventKind::InvalidToolCall, invalid_tool_call: call)
    end
  end

  # Resolution a driver must apply to a mid-stream invalid tool call
  # (upstream `run::streamed::StreamedResolution`). A repaired call is
  # released back to the turn; a retried or skipped turn is rolled back and
  # abandoned, carrying the synthetic result a skip surfaces to the consumer;
  # an ignored call is dropped and the turn goes on without it.
  struct StreamedResolution
    enum Kind
      Repaired
      TurnAbandoned
      Ignored
    end

    getter kind : Kind
    # The validated replacement tool name, for `Repaired`.
    getter tool_name : String?
    # For a skipped call, the synthetic tool result to surface to the
    # consumer stream.
    getter skipped_tool_result : Completion::UserContent?

    def initialize(
      @kind : Kind,
      @tool_name : String? = nil,
      @skipped_tool_result : Completion::UserContent? = nil,
    )
    end

    def self.repaired(tool_name : String) : self
      new(Kind::Repaired, tool_name: tool_name)
    end

    def self.turn_abandoned(skipped_tool_result : Completion::UserContent? = nil) : self
      new(Kind::TurnAbandoned, skipped_tool_result: skipped_tool_result)
    end

    # Drop the call from the assembly and keep reading the reply.
    def self.ignored : self
      new(Kind::Ignored)
    end
  end

  # One invalid tool call surfaced mid-stream, awaiting resolution. For
  # malformed arguments its function retains the raw text and the readable
  # object prefix (v0.44 ToolFunction); the typed recovery reason stays intact.
  struct StreamedInvalidToolCall
    getter tool_call : Completion::ToolCall
    getter args : String?
    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter reason : InvalidToolCallReason

    def initialize(
      @tool_call : Completion::ToolCall,
      @args : String? = nil,
      @executable_tool_names : Set(String) = Set(String).new,
      @allowed_tool_names : Set(String) = Set(String).new,
      @reason : InvalidToolCallReason = InvalidToolCallReason.unknown_tool,
    )
    end
  end

  # Snapshot of a streamed turn at the moment an invalid tool call appeared
  # (upstream `PartialStreamedTurn`): the turn the reply began, the content the
  # stream folded so far, and the calls the turn already validated.
  struct PartialStreamedTurn
    getter pending_tool_calls : Array(Completion::ToolCall)
    getter head : Completion::AssistantMessage?
    getter content : Array(Completion::AssistantContent)?

    def initialize(
      @pending_tool_calls : Array(Completion::ToolCall) = [] of Completion::ToolCall,
      @head : Completion::AssistantMessage? = nil,
      @content : Array(Completion::AssistantContent)? = nil,
    )
    end

    # The assistant message representing this partial turn (reasoning, then
    # text, then calls), including `current_tool_call` when provided
    # (upstream `PartialStreamedTurn::assistant_message`). Nil when the turn
    # has produced no representable content.
    def assistant_message(current_tool_call : Completion::ToolCall? = nil) : Completion::Message?
      calls = @pending_tool_calls + (current_tool_call ? [current_tool_call] : [] of Completion::ToolCall)
      source = @content || [] of Completion::AssistantContent
      items = source.compact_map do |part|
        if call = part.tool_call
          position = calls.index { |kept| kept.id == call.id }
          next unless position
          kept = calls.delete_at(position)
          kept.native = call.native
          Completion::AssistantContent.new(Completion::AssistantContent::Kind::ToolCall, tool_call: kept)
        else
          part unless part.blank?
        end
      end
      calls.each do |call|
        call.native = nil
        items << Completion::AssistantContent.new(Completion::AssistantContent::Kind::ToolCall, tool_call: call)
      end
      return if items.empty?
      head = @head || Crig::Operation::Completion.relayed_response(items).continued([] of Completion::AssistantContent)
      Completion::Message.assistant(head.with_content(items))
    end

    # Rollback messages for a retried or skipped streamed turn: the partial
    # assistant turn plus a user message carrying `feedback` for the invalid
    # call and a synthetic "not executed" result for each validated peer
    # (upstream `PartialStreamedTurn::rollback_messages`). Call ids are
    # preserved so synthetic results correlate with their diagnostic calls.
    def rollback_messages(
      invalid_tool_call : Completion::ToolCall,
      feedback : String,
    ) : Tuple(Completion::Message, Completion::Message)?
      assistant = assistant_message(invalid_tool_call) || return

      content = assistant.content.to_a.map(&.as(Completion::AssistantContent))
      results = Transcript.invalid_call_feedback(content, invalid_tool_call.id, feedback)

      {assistant, Completion::Message.user(results)}
    end
  end

  # The assembled streamed turn, fed to AgentRun#streamed_turn.
  struct StreamedTurn
    getter choice : Array(Completion::AssistantContent)
    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter head : Completion::AssistantMessage?

    def initialize(
      @choice : Array(Completion::AssistantContent) = [] of Completion::AssistantContent,
      @executable_tool_names : Set(String) = Set(String).new,
      @allowed_tool_names : Set(String) = Set(String).new,
      @head : Completion::AssistantMessage? = nil,
    )
    end
  end
end

require "./streamed_turn_assembler"
