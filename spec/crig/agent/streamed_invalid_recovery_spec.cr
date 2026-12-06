require "../../spec_helper"

# Upstream #2447: a streamed call that closes with input that is not JSON must
# not end the run by itself. The provider stream reports it as a typed
# `MalformedToolInput`; the run routes that into the same invalid-tool recovery
# it offers for an unknown name. Every cell here checks what the *model* sees on
# the next request — the rollback messages and feedback tool results — and that
# the default policy is still fail-fast.
#
# Ported from `crates/rig-agent/src/run/streamed/tests.rs` and
# `crates/rig-agent/src/agent/streaming/malformed_tool_args_tests.rs`.
private RAW_MALFORMED_ARGS = %({"x": 2, "y": \u0001)
private MALFORMED_DETAIL   = "expected value at line 1 column 15"

private def recovery_assembler(allowed : Array(String) = ["add"])
  Crig::StreamedTurnAssembler.new(allowed.to_set, allowed.to_set)
end

private def recovery_call(id : String = "tc_1", name : String = "default_api", args : String = %({"x": 1}))
  Crig::Completion::ToolCall.from_wire(
    id,
    Crig::Completion::ToolFunction.new(name, JSON.parse(args)),
  )
end

# The item a call's part ends with, carrying the call the model emitted.
private def recovery_call_item(call : Crig::Completion::ToolCall, part : Int32 = 0)
  SpecNative.item(Crig::Streaming::StreamEvent.ended(
    SpecNative.part(part),
    Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: call)))
end

# A validated peer call: the model emitted it in the same turn, so it is held
# as a pending tool call.
private def recovery_ingest_valid(assembler : Crig::StreamedTurnAssembler, call : Crig::Completion::ToolCall, part : Int32 = 0)
  assembler.ingest(recovery_call_item(call, part))
end

private def recovery_ingest_invalid(assembler : Crig::StreamedTurnAssembler, call : Crig::Completion::ToolCall, part : Int32 = 0) : Crig::StreamedInvalidToolCall
  events = assembler.ingest(recovery_call_item(call, part))
  events.first.invalid_tool_call.not_nil!
end

# The partial turn the assembler reports once the given items have folded.
private def recovery_partial(assembler : Crig::StreamedTurnAssembler, items : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent)) = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)) : Crig::PartialStreamedTurn
  reply = SpecNativeReply.new(items)
  while reply.next_item
  end
  assembler.partial_turn(reply.partial)
end

private def recovery_ingest_malformed(
  assembler : Crig::StreamedTurnAssembler,
  name : String = "add",
  call_id : String = "tool_call_1",
  detail : String = MALFORMED_DETAIL,
) : Crig::StreamedInvalidToolCall
  input = Crig::Operation::MalformedToolInput.new(name, call_id, RAW_MALFORMED_ARGS, detail)
  assembler.surface_malformed_input(input).first.invalid_tool_call.not_nil!
end

# A run parked on its first model call, so a streamed invalid call can be
# resolved against it.
private def recovery_run(max_turns : Int32 = 2, retries : Int32 = 1) : Crig::AgentRun
  run = Crig::AgentRun.new("use the tool").max_turns(max_turns).max_invalid_tool_call_retries(retries)
  run.next_step
  run
end

private def recovery_tool_results(run : Crig::AgentRun) : Array(Crig::Completion::ToolResult)
  run.messages.last.content.map do |item|
    item.as(Crig::Completion::UserContent).tool_result.not_nil!
  end
end

describe "streamed invalid tool call recovery" do
  it "rolls a retried turn back with the partial turn and its feedback" do
    run = recovery_run
    assembler = recovery_assembler
    reasoning = Crig::Completion::Reasoning.new("thinking")
    items = [
      SpecNative.item(Crig::Streaming::StreamEvent.start(SpecNative.part(0), SpecNative::PartKind::Reasoning)),
      SpecNative.item(Crig::Streaming::StreamEvent.reasoning(SpecNative.part(0), "thinking")),
      SpecNative.item(Crig::Streaming::StreamEvent.ended(SpecNative.part(0),
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning))),
      SpecNative.item(Crig::Streaming::StreamEvent.start(SpecNative.part(1), SpecNative::PartKind::Text)),
      SpecNative.item(Crig::Streaming::StreamEvent.text(SpecNative.part(1), "thinking ")),
    ]
    items.each { |item| assembler.ingest(item) }
    invalid = recovery_ingest_invalid(assembler, recovery_call, part: 2)
    partial = recovery_partial(assembler, items)

    partial.content.not_nil!.compact_map { |content| content.text.try(&.text) }.should eq(["thinking "])
    partial.assistant_message(invalid.tool_call).should_not be_nil
    context = run.streamed_invalid_tool_call_context(partial, invalid)
    context.is_streaming?.should be_true
    context.tool_name.should eq("default_api")
    context.tool_call_id.should eq("tc_1")
    context.reason.kind.unknown_tool?.should be_true
    # The diagnostic history ends with the partial assistant turn under
    # inspection, not with the buffered one.
    context.chat_history.last.role.should eq(Crig::Completion::Message::Role::Assistant)
    context.chat_history.last.content.size.should eq(3)

    resolution = run.resolve_streamed_invalid_tool_call(
      partial, invalid, Crig::InvalidToolCallHookAction.retry("use add instead"))

    resolution.kind.turn_abandoned?.should be_true
    resolution.skipped_tool_result.should be_nil
    assembler.resolve_pending_invalid(resolution).should be_empty

    # Usage from the drained stream is still recordable after the rollback.
    run.record_streamed_completion_call(Crig::Completion::Usage.new)

    run.messages.size.should eq(3)
    assistant = run.messages[1]
    assistant.role.should eq(Crig::Completion::Message::Role::Assistant)
    assistant.content.map { |item| item.as(Crig::Completion::AssistantContent).kind }
      .should eq([Crig::Completion::AssistantContent::Kind::Reasoning,
                  Crig::Completion::AssistantContent::Kind::Text,
                  Crig::Completion::AssistantContent::Kind::ToolCall])

    feedback = recovery_tool_results(run)
    feedback.size.should eq(1)
    feedback.first.call.wire.should eq("tc_1")
    feedback.first.content.first.text.not_nil!.text.should eq("use add instead")

    step = run.next_step
    step.call_model?.should be_true
    step.turn.should eq(2)
    run.turn.should eq(2)
  end

  it "answers validated peers with a not-executed result when a sibling invalidates the turn" do
    run = recovery_run
    assembler = recovery_assembler
    recovery_ingest_valid(assembler, recovery_call(id: "tc_ok", name: "add"), part: 0)
    invalid = recovery_ingest_invalid(assembler, recovery_call, part: 1)

    resolution = run.resolve_streamed_invalid_tool_call(
      recovery_partial(assembler), invalid,
      Crig::InvalidToolCallHookAction.retry("use add instead"))
    run.record_streamed_completion_call(Crig::Completion::Usage.new)

    resolution.kind.turn_abandoned?.should be_true
    results = recovery_tool_results(run)
    results.size.should eq(2)
    results[0].call.wire.should eq("tc_ok")
    results[0].content.first.text.not_nil!.text
      .should eq(Crig::Transcript::TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER)
    results[1].call.wire.should eq("tc_1")
  end

  it "fails malformed arguments fast with the provider's report" do
    run = recovery_run(retries: 0)
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)
    partial = recovery_partial(assembler)

    error = expect_raises(Crig::Completion::PromptError) do
      run.resolve_streamed_invalid_tool_call(partial, invalid, Crig::InvalidToolCallHookAction.fail)
    end

    error.kind.report?.should be_true
    error.report.not_nil!.kind.should eq(Crig::ErrorKind::Response)
    error.message.not_nil!.should contain("tool call `add` arrived with malformed JSON input")
    error.message.not_nil!.should contain(MALFORMED_DETAIL)
    # Fail-fast: the turn was not rolled back and no second request is made.
    run.messages.size.should eq(1)
    expect_raises(Crig::Completion::PromptError) { run.next_step }
  end

  it "shows the hook the malformed reason and the raw text" do
    run = recovery_run
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)

    context = run.streamed_invalid_tool_call_context(recovery_partial(assembler), invalid)

    context.tool_name.should eq("add")
    context.tool_call_id.should eq("tool_call_1")
    context.reason.kind.malformed_arguments?.should be_true
    context.reason.error.should eq(MALFORMED_DETAIL)
    context.args.should eq(RAW_MALFORMED_ARGS)
    context.is_streaming?.should be_true
    # The diagnostic turn keeps the readable prefix and the exact invalid input.
    diagnosed = context.chat_history.last.content.last.as(Crig::Completion::AssistantContent)
    diagnosed.tool_call.not_nil!.function.name.should eq("add")
    diagnosed.tool_call.not_nil!.function.arguments.should eq(JSON.parse(%({"x":2})))
    diagnosed.tool_call.not_nil!.function.invalid_arguments.should eq(RAW_MALFORMED_ARGS)
  end

  it "retries malformed arguments with feedback when the budget allows" do
    run = recovery_run
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)

    resolution = run.resolve_streamed_invalid_tool_call(
      recovery_partial(assembler), invalid,
      Crig::InvalidToolCallHookAction.retry("arguments were not JSON; try again"))

    resolution.kind.turn_abandoned?.should be_true
    results = recovery_tool_results(run)
    results.size.should eq(1)
    results.first.call.wire.should eq("tool_call_1")
    results.first.content.first.text.not_nil!.text.should contain("not JSON")
    run.next_step.turn.should eq(2)
  end

  it "retries malformed arguments only within the retry budget" do
    run = recovery_run(retries: 0)
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)

    error = expect_raises(Crig::Completion::PromptError) do
      run.resolve_streamed_invalid_tool_call(
        recovery_partial(assembler), invalid,
        Crig::InvalidToolCallHookAction.retry("try again"))
    end

    # The new reason does not widen the budget: the original report surfaces.
    error.message.not_nil!.should contain("malformed JSON input")
    run.messages.size.should eq(1)
  end

  it "skips malformed arguments by feeding the parse failure back" do
    run = recovery_run
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)

    resolution = run.resolve_streamed_invalid_tool_call(
      recovery_partial(assembler), invalid,
      Crig::InvalidToolCallHookAction.skip("add: arguments were not valid JSON"))

    resolution.kind.turn_abandoned?.should be_true
    skipped = resolution.skipped_tool_result.not_nil!.tool_result.not_nil!
    skipped.call.wire.should eq("tool_call_1")
    skipped.call.provider.not_nil!.as_str.should eq("tool_call_1")
    reason = skipped.content.first.text.not_nil!.text
    reason.should contain("not valid JSON")
    # The model sees the reason, never the raw bytes.
    reason.should_not contain(RAW_MALFORMED_ARGS)

    results = recovery_tool_results(run)
    results.first.call.wire.should eq("tool_call_1")
    results.first.content.first.text.not_nil!.text.should eq(reason)
    run.next_step.turn.should eq(2)
  end

  it "repairs an unknown name and releases the renamed call" do
    run = recovery_run
    assembler = recovery_assembler
    call = recovery_call(args: %({"x": 1}))
    invalid = recovery_ingest_invalid(assembler, call)
    invalid.args.should eq(%({"x":1}))

    resolution = run.resolve_streamed_invalid_tool_call(
      recovery_partial(assembler), invalid, Crig::InvalidToolCallHookAction.repair("add"))

    resolution.kind.repaired?.should be_true
    resolution.tool_name.should eq("add")

    events = assembler.resolve_pending_invalid(resolution)
    events.size.should eq(1)
    events.first.kind.should eq(Crig::StreamedTurnEventKind::EmitToolCall)
    released = events.first.call.not_nil!
    released.id.wire.should eq("tc_1")
    released.function.name.should eq("add")
    released.function.arguments.should eq(JSON.parse(%({"x": 1})))
  end

  it "refuses to repair malformed arguments" do
    run = recovery_run
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)

    error = expect_raises(Crig::Completion::PromptError) do
      run.resolve_streamed_invalid_tool_call(
        recovery_partial(assembler), invalid, Crig::InvalidToolCallHookAction.repair("add"))
    end

    # Repair rewrites a name, never argument bytes: fail closed with the report.
    error.message.not_nil!.should contain("malformed JSON input")
    assembler.resolve_pending_invalid(Crig::StreamedResolution.turn_abandoned).should be_empty
  end

  it "rejects a repair to a name the turn does not allow" do
    run = recovery_run
    assembler = recovery_assembler
    invalid = recovery_ingest_invalid(assembler, recovery_call)

    error = expect_raises(Crig::Completion::PromptError) do
      run.resolve_streamed_invalid_tool_call(
        recovery_partial(assembler), invalid, Crig::InvalidToolCallHookAction.repair("subtract"))
    end

    error.kind.unknown_tool_call?.should be_true
    error.tool_name.should eq("subtract")
  end

  it "requires a pending model step" do
    run = Crig::AgentRun.new("use the tool").max_turns(2)
    assembler = recovery_assembler
    invalid = recovery_ingest_malformed(assembler)

    error = expect_raises(Crig::Completion::PromptError) do
      run.resolve_streamed_invalid_tool_call(
        recovery_partial(assembler), invalid, Crig::InvalidToolCallHookAction.fail)
    end

    error.message.not_nil!.should contain("without a pending CallModel step")
  end

  it "records usage for the retried turn and again for the next turn" do
    run = recovery_run
    assembler = recovery_assembler
    invalid = recovery_ingest_invalid(assembler, recovery_call)

    run.resolve_streamed_invalid_tool_call(
      recovery_partial(assembler), invalid, Crig::InvalidToolCallHookAction.retry("use add"))
    run.record_streamed_completion_call(Crig::Completion::Usage.new(input_tokens: 4))
    run.next_step

    # The next attempt records its own call: the per-turn guard resets with
    # the request, not with the run.
    run.record_streamed_completion_call(Crig::Completion::Usage.new(input_tokens: 6))
    run.completion_calls.size.should eq(2)
    run.usage.input_tokens.should eq(10)
  end

  it "cannot retry a streamed turn past the total turn budget" do
    run = recovery_run(max_turns: 1)
    assembler = recovery_assembler
    invalid = recovery_ingest_invalid(assembler, recovery_call)

    resolution = run.resolve_streamed_invalid_tool_call(
      recovery_partial(assembler), invalid, Crig::InvalidToolCallHookAction.retry("use add"))
    resolution.kind.turn_abandoned?.should be_true

    error = expect_raises(Crig::Completion::PromptError) { run.next_step }
    error.kind.max_turns_error?.should be_true
    run.turn.should eq(1)
  end

  it "carries the reasoning parts that ended so far" do
    assembler = recovery_assembler
    reasoning = Crig::Completion::Reasoning.new("because")
    items = [
      SpecNative.item(Crig::Streaming::StreamEvent.start(SpecNative.part(0), SpecNative::PartKind::Reasoning)),
      SpecNative.item(Crig::Streaming::StreamEvent.reasoning(SpecNative.part(0), "because")),
      SpecNative.item(Crig::Streaming::StreamEvent.ended(SpecNative.part(0),
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning))),
    ]
    items.each { |item| assembler.ingest(item) }

    partial = recovery_partial(assembler, items)

    partial.content.not_nil!.compact_map(&.reasoning).map(&.text).should eq(["because"])
    partial.content.not_nil!.compact_map { |content| content.text.try(&.text) }.should be_empty
  end

  it "is no assistant message when the turn produced nothing" do
    Crig::PartialStreamedTurn.new.assistant_message(nil).should be_nil
  end
end
