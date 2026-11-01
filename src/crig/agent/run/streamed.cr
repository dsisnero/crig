require "../../operation/malformed_tool_input"
require "../../transcript"
require "../invalid_tool_call_reason"

module Crig
  enum StreamedTurnEventKind
    EmitIngested
    EmitToolCall
    EmitToolCallDelta
    InvalidToolCall
    Completed
  end

  struct StreamedTurnEvent
    getter kind : StreamedTurnEventKind
    getter invalid_tool_call : StreamedInvalidToolCall?
    getter call : Completion::ToolCall?
    getter usage : Completion::Usage?

    def initialize(
      @kind : StreamedTurnEventKind,
      @invalid_tool_call : StreamedInvalidToolCall? = nil,
      @call : Completion::ToolCall? = nil,
      @usage : Completion::Usage? = nil,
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

    def self.completed(usage : Completion::Usage? = nil) : self
      new(StreamedTurnEventKind::Completed, usage: usage)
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
  # malformed arguments its `tool_call.function.arguments` is null: no object
  # was ever parsed (upstream `StreamedInvalidToolCall`, #2447).
  struct StreamedInvalidToolCall
    getter tool_call : Completion::ToolCall
    getter internal_call_id : String
    getter args : String?
    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter reason : InvalidToolCallReason

    def initialize(
      @tool_call : Completion::ToolCall,
      @internal_call_id : String,
      @args : String? = nil,
      @executable_tool_names : Set(String) = Set(String).new,
      @allowed_tool_names : Set(String) = Set(String).new,
      @reason : InvalidToolCallReason = InvalidToolCallReason.unknown_tool,
    )
    end
  end

  # Snapshot of a streamed turn at the moment an invalid tool call appeared.
  struct PartialStreamedTurn
    getter message_id : String?
    getter text : String?
    getter reasoning : Array(Completion::Reasoning)
    getter pending_tool_calls : Array(Completion::ToolCall)

    def initialize(
      @message_id : String? = nil,
      @text : String? = nil,
      @reasoning : Array(Completion::Reasoning) = [] of Completion::Reasoning,
      @pending_tool_calls : Array(Completion::ToolCall) = [] of Completion::ToolCall,
    )
    end

    # The assistant message representing this partial turn (reasoning, then
    # text, then calls), including `current_tool_call` when provided
    # (upstream `PartialStreamedTurn::assistant_message`). Nil when the turn
    # has produced no representable content.
    def assistant_message(current_tool_call : Completion::ToolCall? = nil) : Completion::Message?
      items = [] of Completion::UserContent | Completion::AssistantContent
      @reasoning.each do |reasoning|
        items << Completion::AssistantContent.new(
          Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
      end
      if text = @text
        unless text.empty?
          items << Completion::AssistantContent.text(text)
        end
      end
      (@pending_tool_calls + (current_tool_call ? [current_tool_call] : [] of Completion::ToolCall)).each do |tool_call|
        items << Completion::AssistantContent.new(
          Completion::AssistantContent::Kind::ToolCall, tool_call: tool_call)
      end
      return if items.empty?

      Completion::Message.new(
        Completion::Message::Role::Assistant,
        OneOrMany(Completion::UserContent | Completion::AssistantContent).many(items),
        @message_id,
      )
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

      results = @pending_tool_calls.map do |tool_call|
        Transcript.tool_result_for(tool_call, Transcript::TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER)
      end
      results << Transcript.tool_result_for(invalid_tool_call, feedback)

      {assistant, Completion::Message.user(results)}
    end
  end

  # The assembled streamed turn, fed to AgentRun#streamed_turn.
  struct StreamedTurn
    getter message_id : String?
    getter choice : OneOrMany(Completion::AssistantContent)
    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter internal_call_ids : Array(Tuple(String, String))

    def initialize(
      @message_id : String? = nil,
      @choice : OneOrMany(Completion::AssistantContent) = OneOrMany(Completion::AssistantContent).one(Completion::AssistantContent.text("")),
      @executable_tool_names : Set(String) = Set(String).new,
      @allowed_tool_names : Set(String) = Set(String).new,
      @internal_call_ids : Array(Tuple(String, String)) = [] of Tuple(String, String),
    )
    end
  end

  struct ToolCallDeltaState
    property? name_validated : Bool
    property buffered_arguments : Array(String)

    def initialize
      @name_validated = false
      @buffered_arguments = [] of String
    end
  end

  enum PendingInvalidKind
    FullCall
    NameDelta
    MalformedArgs
  end

  struct PendingInvalid
    getter kind : PendingInvalidKind
    getter tool_call : Completion::ToolCall?
    getter internal_call_id : String

    def initialize(@kind : PendingInvalidKind, @tool_call : Completion::ToolCall? = nil, @internal_call_id : String = "")
    end
  end

  # Sans-IO accumulator that assembles one streamed model turn.
  class StreamedTurnAssembler
    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter text : String
    property? saw_text : Bool
    getter accumulated_reasoning : Array(Completion::Reasoning)
    getter pending_reasoning_delta_text : String
    getter pending_reasoning_delta_id : String?
    getter pending_tool_calls : Array(Tuple(Completion::ToolCall, String))
    getter pending_invalid : PendingInvalid?
    # Reasoning text streamed so far, per reasoning part. Upstream keys the
    # aggregation by the part's position; the port's delta item carries the
    # part's id, which is what a fragment can be grouped by here.
    getter reasoning_deltas : Hash(String?, String)
    # Calls an `Ignored` resolution dropped: the reply's own response still
    # carries them, and `finish` leaves them out (upstream `ignored_calls`).
    getter ignored_call_ids : Array(String)
    # Stable per-part correlators, minted for the parts the reply never named.
    getter reasoning_correlators : Hash(String?, String)

    def initialize(@executable_tool_names : Set(String), @allowed_tool_names : Set(String))
      @text = ""
      @saw_text = false
      @accumulated_reasoning = [] of Completion::Reasoning
      @pending_reasoning_delta_text = ""
      @pending_reasoning_delta_id = nil
      @pending_tool_calls = [] of Tuple(Completion::ToolCall, String)
      @pending_invalid = nil
      @reasoning_deltas = {} of String? => String
      @reasoning_correlators = {} of String? => String
      @ignored_call_ids = [] of String
    end

    def aggregated_text : String
      @text
    end

    # The reasoning text accumulated so far for the part identified by `id`
    # (upstream `StreamedTurnAssembler::aggregated_reasoning`).
    def aggregated_reasoning(id : String?) : String
      @reasoning_deltas[id]? || ""
    end

    # The stable name of the reasoning part a fragment belongs to: the
    # provider's own id when the fragment carries one, else the id minted for
    # the part the reply never named (the port's delta shape has no part index
    # to correlate by).
    def reasoning_correlator(id : String?) : String
      @reasoning_correlators[id] ||= id || Crig.generate_id
    end

    def ingest(item : StreamedAssistantContent) : Array(StreamedTurnEvent)
      case item.kind
      in .text?
        if !@saw_text
          @text = ""
          @saw_text = true
        end
        @text += item.message || ""
        [StreamedTurnEvent.emit_ingested]
      in .reasoning?
        if r = item.reasoning
          Crig.merge_reasoning_blocks(@accumulated_reasoning, r)
        end
        [StreamedTurnEvent.emit_ingested]
      in .reasoning_delta?
        delta = item.reasoning_delta || ""
        id = item.reasoning.try(&.id)
        @reasoning_deltas[id] = aggregated_reasoning(id) + delta
        @pending_reasoning_delta_text += delta
        if @pending_reasoning_delta_id.nil?
          @pending_reasoning_delta_id = id
        end
        [StreamedTurnEvent.emit_ingested]
      in .tool_call?
        tc = item.tool_call
        icid = item.internal_call_id || ""
        if tc && !@allowed_tool_names.includes?(tc.function.name)
          invalid = StreamedInvalidToolCall.new(
            tool_call: tc,
            internal_call_id: icid,
            args: tc.function.arguments.to_json,
            executable_tool_names: @executable_tool_names,
            allowed_tool_names: @allowed_tool_names,
          )
          @pending_invalid = PendingInvalid.new(PendingInvalidKind::FullCall, tc, icid)
          [StreamedTurnEvent.invalid_tool_call(invalid)]
        elsif tc
          @pending_tool_calls << {tc, icid}
          # Only a validated call is released; its fragments stay held until
          # here, so a rejected call never surfaces one.
          [StreamedTurnEvent.emit_tool_call(tc)]
        else
          [] of StreamedTurnEvent
        end
      in .tool_call_delta?
        [] of StreamedTurnEvent
      in .final?
        [StreamedTurnEvent.completed]
      in .unknown?
        [] of StreamedTurnEvent
      end
    end

    # Surface a call whose arguments were not JSON, the error that ended the
    # reply, for resolution (upstream
    # `StreamedTurnAssembler::surface_malformed_input`, #2447). Raw argument
    # text and call identity are retained; the parsed arguments stay null.
    def surface_malformed_input(detail : Crig::Operation::MalformedToolInput) : Array(StreamedTurnEvent)
      return [] of StreamedTurnEvent if detail.tool_name.empty?

      tool_call = Completion::ToolCall.new(
        detail.call_id,
        Completion::ToolFunction.new(detail.tool_name, JSON::Any.new(nil)),
        provider: detail.call_id.empty? ? nil : Completion::ProviderCallId.new(detail.call_id),
      )
      @pending_invalid = PendingInvalid.new(PendingInvalidKind::MalformedArgs, tool_call, "")
      [StreamedTurnEvent.invalid_tool_call(StreamedInvalidToolCall.new(
        tool_call: tool_call,
        internal_call_id: "",
        args: detail.raw,
        executable_tool_names: @executable_tool_names,
        allowed_tool_names: @allowed_tool_names,
        reason: InvalidToolCallReason.malformed_arguments(detail.detail),
      ))]
    end

    # Snapshot of the turn so far, for diagnostics and rollback messages
    # (upstream `StreamedTurnAssembler::partial_turn`). Unlike upstream, which
    # rebuilds the reasoning parts from what the stream folded so far, the
    # assembler already retains the ended reasoning, so no ended choice is
    # needed.
    def partial_turn(message_id : String?) : PartialStreamedTurn
      PartialStreamedTurn.new(
        message_id: message_id,
        text: @text.empty? ? nil : @text,
        reasoning: @accumulated_reasoning.dup,
        pending_tool_calls: @pending_tool_calls.map(&.[0]),
      )
    end

    # Apply the run's resolution for the invalid tool call surfaced by the
    # last `InvalidToolCall` event (upstream
    # `StreamedTurnAssembler::resolve_pending_invalid`). A repaired call is
    # released under its new name; an abandoned turn drops the call, and so
    # does an ignored one, which leaves the turn to go on without it.
    def resolve_pending_invalid(resolution : StreamedResolution) : Array(StreamedTurnEvent)
      pending = @pending_invalid
      return [] of StreamedTurnEvent unless pending
      @pending_invalid = nil

      case resolution.kind
      in .repaired?
        # Repair is rejected upstream for malformed arguments (the run fails
        # closed), so reaching here would be a protocol violation: the call is
        # not resurrected.
        return [] of StreamedTurnEvent if pending.kind.malformed_args?
        tool_call = pending.tool_call || return [] of StreamedTurnEvent
        repaired = tool_call
        if name = resolution.tool_name
          repaired = Completion::ToolCall.new(
            tool_call.id,
            Completion::ToolFunction.new(name, tool_call.function.arguments),
            tool_call.call_id,
            tool_call.signature,
            tool_call.additional_params,
            tool_call.provider,
          )
        end
        @pending_tool_calls << {repaired, pending.internal_call_id}
        [StreamedTurnEvent.emit_tool_call(repaired)]
      in .ignored?
        if tool_call = pending.tool_call
          @ignored_call_ids << tool_call.id
        end
        [] of StreamedTurnEvent
      in .turn_abandoned?
        [] of StreamedTurnEvent
      end
    end

    # The reply's choice without the calls an `Ignored` resolution dropped. An
    # ignored-only turn has no content left, which its empty text item
    # represents (`OneOrMany` cannot be empty).
    private def without_ignored_calls(choice : OneOrMany(Completion::AssistantContent)) : OneOrMany(Completion::AssistantContent)
      return choice if @ignored_call_ids.empty?

      kept = choice.to_a.reject do |content|
        tool_call = content.tool_call
        tool_call && @ignored_call_ids.includes?(tool_call.id)
      end
      return OneOrMany(Completion::AssistantContent).one(Completion::AssistantContent.text("")) if kept.empty?

      OneOrMany(Completion::AssistantContent).many(kept)
    end

    def finish(message_id : String?, final_choice : OneOrMany(Completion::AssistantContent)) : StreamedTurn
      internal_call_ids = @pending_tool_calls.map { |tool_call, icid| {tool_call.id, icid} }

      if @accumulated_reasoning.empty? && !@pending_reasoning_delta_text.empty?
        assembled = Completion::Reasoning.new(@pending_reasoning_delta_text)
        if id = @pending_reasoning_delta_id
          assembled = assembled.with_id(id)
        end
        @accumulated_reasoning << assembled
      end

      accepted = without_ignored_calls(final_choice)
      choice = if !@pending_tool_calls.empty? || !@accumulated_reasoning.empty?
                 text_items = Crig.assistant_text_items_from_choice(accepted)
                 tool_items = @pending_tool_calls.map { |tool_call, _| Completion::AssistantContent.tool_call(tool_call.id, tool_call.function.name, tool_call.function.arguments) }
                 ordered = Crig.ordered_streaming_assistant_content(@accumulated_reasoning, text_items, tool_items)
                 ordered || accepted
               else
                 accepted
               end

      StreamedTurn.new(
        message_id: message_id,
        choice: choice,
        executable_tool_names: @executable_tool_names,
        allowed_tool_names: @allowed_tool_names,
        internal_call_ids: internal_call_ids,
      )
    end
  end
end

module Crig
  def self.merge_reasoning_blocks(accumulated : Array(Completion::Reasoning), incoming : Completion::Reasoning)
    existing = accumulated.reverse_each.find { |reasoning| reasoning.id == incoming.id && reasoning.id && incoming.id }
    if existing
      existing.content.concat(incoming.content)
    else
      accumulated << incoming
    end
  end

  def self.ordered_streaming_assistant_content(
    reasoning_items : Array(Completion::Reasoning),
    text_items : Array(Completion::AssistantContent),
    trailing_items : Array(Completion::AssistantContent),
  ) : OneOrMany(Completion::AssistantContent)?
    content_items = [] of Completion::AssistantContent
    reasoning_items.each { |reasoning| content_items << Completion::AssistantContent.reasoning(reasoning.display_text) }
    content_items.concat(text_items)
    content_items.concat(trailing_items)
    OneOrMany(Completion::AssistantContent).many(content_items)
  end

  def self.assistant_text_items_from_choice(choice : OneOrMany(Completion::AssistantContent)) : Array(Completion::AssistantContent)
    choice.to_a.select { |content| content.kind.text? && content.text.try(&.text) != "" }
  end
end
