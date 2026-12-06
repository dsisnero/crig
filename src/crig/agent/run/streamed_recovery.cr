require "./streamed"

module Crig
  # The streamed-invalid-call half of the sans-IO run: the recovery hook's
  # context, the fail/retry/repair/skip decision, and the rollback that makes
  # the decision visible to the model on the next request. Upstream keeps these
  # on `AgentRun` in `run/mod.rs`; they live here so `run.cr` stays the state
  # machine and its buffered-turn recovery (upstream #2447).
  class AgentRun
    # The recovery-hook context for an invalid tool call surfaced mid-stream by
    # a `StreamedTurnAssembler` (upstream
    # `AgentRun::streamed_invalid_tool_call_context`).
    def streamed_invalid_tool_call_context(
      partial : PartialStreamedTurn,
      invalid : StreamedInvalidToolCall,
    ) : InvalidToolCallContext
      InvalidToolCallContext.new(
        tool_name: invalid.tool_call.function.name,
        tool_call_id: invalid.tool_call.id.wire,
        args: invalid.args,
        available_tools: invalid.executable_tool_names.to_a,
        allowed_tools: invalid.allowed_tool_names.to_a,
        tool_choice: @tool_choice,
        chat_history: streamed_diagnostic_history(partial, invalid.tool_call),
        is_streaming: true,
        reason: invalid.reason,
      )
    end

    # Resolve an invalid tool call surfaced mid-stream
    # (upstream `AgentRun::resolve_streamed_invalid_tool_call`).
    #
    # Applies the buffered turn's recovery policy with rollback messages built
    # from the partial turn: `Fail` fails the run, `Retry` rolls the turn back
    # with corrective feedback while budget remains, `Repair` changes only a
    # name (a malformed call fails closed) and releases the renamed call, and
    # `Skip` records a synthetic result for the call. Retry and skip abandon
    # the stream. Raises without a pending model step.
    def resolve_streamed_invalid_tool_call(
      partial : PartialStreamedTurn,
      invalid : StreamedInvalidToolCall,
      action : InvalidToolCallHookAction,
    ) : StreamedResolution
      unless @state.awaiting_model?
        raise protocol_violation(
          "resolve_streamed_invalid_tool_call called without a pending CallModel step")
      end

      history = streamed_diagnostic_history(partial, invalid.tool_call)
      case action.kind
      in .fail?
        reject_invalid_tool_call(invalid, history)
      in .retry?
        if @itc_retries >= @max_invalid_tool_call_retries
          reject_invalid_tool_call(invalid, history)
        end
        @itc_retries += 1
        abandon_streamed_turn(
          partial, invalid, action.feedback || "", history,
          "invalid tool call retry produced no retry messages", nil)
      in .repair?
        # Repair replaces a *name*; it cannot rewrite argument bytes, so
        # repairing malformed input would dispatch a tool with arguments the
        # model never produced. Fail closed with the same report `Fail` gives.
        reject_invalid_tool_call(invalid, history) if invalid.reason.kind.malformed_arguments?

        name = action.tool_name || invalid.tool_call.function.name
        unless invalid.allowed_tool_names.includes?(name.to_s)
          @state = State::Failed
          raise Completion::PromptError.unknown_tool_call(
            name,
            invalid.executable_tool_names.to_a,
            invalid.allowed_tool_names.to_a,
            history,
          )
        end
        StreamedResolution.repaired(name.to_s)
      in .skip?
        if @tool_choice.try(&.none?)
          reject_invalid_tool_call(invalid, history)
        end

        reason = action.reason || ""
        abandon_streamed_turn(
          partial, invalid, reason, history,
          "invalid tool call skip produced no recovery messages",
          Transcript.tool_result_message(invalid.tool_call.id, invalid.tool_call.function.name, reason))
      in .stop?
        @state = State::Failed
        raise Completion::PromptError.prompt_cancelled(history, action.reason || "terminated")
      end
    end

    # Resolve a streamed invalid call as ignored: the driver drops it from the
    # assembly and keeps reading the reply, and nothing of the call enters the
    # run (upstream `AgentRun::ignore_streamed_invalid_tool_call`). Raises
    # without a pending model step.
    def ignore_streamed_invalid_tool_call : StreamedResolution
      unless @state.awaiting_model?
        raise protocol_violation(
          "ignore_streamed_invalid_tool_call called without a pending CallModel step")
      end

      StreamedResolution.ignored
    end

    # Shared rollback for the streamed Retry and Skip resolutions: push the
    # partial turn's rollback messages and abandon the turn, or fail the run
    # when the partial turn yields no rollback messages (upstream
    # `AgentRun::abandon_streamed_turn`).
    private def abandon_streamed_turn(
      partial : PartialStreamedTurn,
      invalid : StreamedInvalidToolCall,
      feedback : String,
      history : Array(Completion::Message),
      no_messages_reason : String,
      skipped_tool_result : Completion::UserContent?,
    ) : StreamedResolution
      rollback = partial.rollback_messages(invalid.tool_call, feedback)
      unless rollback
        @state = State::Failed
        raise Completion::PromptError.prompt_cancelled(history, no_messages_reason)
      end

      assistant_message, user_message = rollback
      @new_messages << assistant_message
      @new_messages << user_message
      @rollback_pending = true
      @state = State::PreparingRequest
      StreamedResolution.turn_abandoned(skipped_tool_result)
    end

    # Report the rejected call as an unknown tool or a malformed-input response
    # error, and fail the run (upstream `validate_invalid_tool_call_action`'s
    # rejection path).
    private def reject_invalid_tool_call(
      invalid : StreamedInvalidToolCall,
      history : Array(Completion::Message),
    ) : NoReturn
      @state = State::Failed
      case invalid.reason.kind
      in .malformed_arguments?
        raise Completion::PromptError.malformed_tool_input(
          invalid.tool_call.function.name, invalid.reason.error || "", history)
      in .unknown_tool?
        raise Completion::PromptError.unknown_tool_call(
          invalid.tool_call.function.name,
          invalid.executable_tool_names.to_a,
          invalid.allowed_tool_names.to_a,
          history,
        )
      end
    end

    # Diagnostic history for a streamed turn: the run's messages plus the
    # partial assistant turn under inspection (upstream
    # `AgentRun::streamed_diagnostic_history`).
    private def streamed_diagnostic_history(
      partial : PartialStreamedTurn,
      current_tool_call : Completion::ToolCall?,
    ) : Array(Completion::Message)
      messages = @new_messages.dup
      if assistant = partial.assistant_message(current_tool_call)
        messages << assistant
      end
      (@chat_history.try(&.dup) || [] of Completion::Message) + messages
    end

    private def protocol_violation(reason : String) : Completion::PromptError
      Completion::PromptError.prompt_cancelled(
        full_history, "agent run driver protocol violation: #{reason}")
    end
  end
end
