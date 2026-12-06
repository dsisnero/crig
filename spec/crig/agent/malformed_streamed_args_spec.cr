require "../../spec_helper"

# A streamed tool call that closes with input that is not JSON must reach the
# invalid-tool recovery with a typed reason instead of ending the run by itself
# (upstream #2447, `run/policy.rs` and `run/streamed.rs`). These cells
# characterize the assembler/policy seam; the engine wiring that consumes the
# typed `MalformedToolInput` error remains.
private RAW_MALFORMED = %({"x": 2, "y": \u0001)

private def malformed_detail(
  name : String = "add",
  call_id : String = "tool_call_1",
  detail : String = "expected value at line 1 column 15",
) : Crig::Operation::MalformedToolInput
  Crig::Operation::MalformedToolInput.new(name, call_id, RAW_MALFORMED, detail)
end

describe "malformed streamed tool arguments" do
  it "surfaces the call with its raw text and a typed reason" do
    allowed = ["add"].to_set
    assembler = Crig::StreamedTurnAssembler.new(allowed, allowed)

    events = assembler.surface_malformed_input(malformed_detail)

    events.size.should eq(1)
    events.first.kind.should eq(Crig::StreamedTurnEventKind::InvalidToolCall)
    invalid = events.first.invalid_tool_call.not_nil!
    invalid.tool_call.id.wire.should eq("tool_call_1")
    invalid.tool_call.function.name.should eq("add")
    # v0.44 keeps the readable prefix and the exact invalid source together.
    invalid.tool_call.function.arguments.should eq(JSON.parse(%({"x":2})))
    invalid.tool_call.function.invalid_arguments.should eq(RAW_MALFORMED)
    # The raw text also survives on the typed recovery diagnostic.
    invalid.args.should eq(RAW_MALFORMED)
    # The provider identity survives so a recovery result can answer the call.
    invalid.tool_call.id.provider.not_nil!.as_str.should eq("tool_call_1")
    invalid.reason.kind.malformed_arguments?.should be_true
    invalid.reason.error.should eq("expected value at line 1 column 15")
    invalid.executable_tool_names.should eq(allowed)

    # The call is held for resolution with its raw bytes intact.
    assembler.pending_invalid.not_nil!.tool_call.function.invalid_arguments.should eq(RAW_MALFORMED)
  end

  it "ignores a malformed call the provider never named" do
    allowed = ["add"].to_set
    assembler = Crig::StreamedTurnAssembler.new(allowed, allowed)

    assembler.surface_malformed_input(malformed_detail(name: "")).should be_empty
    assembler.pending_invalid.should be_nil
  end

  it "keeps the unknown-name reason for a disallowed call" do
    allowed = ["add"].to_set
    assembler = Crig::StreamedTurnAssembler.new(allowed, allowed)
    call = Crig::Completion::ToolCall.from_wire(
      "call_1",
      Crig::Completion::ToolFunction.new("subtract", JSON.parse(%({"x":1}))),
    )

    events = assembler.ingest(SpecNative.item(Crig::Streaming::StreamEvent.ended(
      SpecNative.part(0),
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: call))))
    invalid = events.first.invalid_tool_call.not_nil!
    invalid.reason.kind.unknown_tool?.should be_true
    invalid.reason.error.should be_nil
  end

  it "carries the reason on the hook's invalid-tool context" do
    allowed = ["add"].to_set
    assembler = Crig::StreamedTurnAssembler.new(allowed, allowed)
    invalid = assembler.surface_malformed_input(malformed_detail).first.invalid_tool_call.not_nil!

    context = Crig::InvalidToolCallContext.new(
      tool_name: invalid.tool_call.function.name,
      tool_call_id: invalid.tool_call.id.wire,
      args: invalid.args,
      available_tools: invalid.executable_tool_names.to_a,
      allowed_tools: invalid.allowed_tool_names.to_a,
      chat_history: [] of Crig::Completion::Message,
      is_streaming: true,
      reason: invalid.reason,
    )

    context.reason.kind.malformed_arguments?.should be_true
    context.args.should eq(RAW_MALFORMED)
    context.is_streaming?.should be_true
    # The default reason stays the unknown-name one.
    Crig::InvalidToolCallContext.new(
      tool_name: "subtract",
      available_tools: ["add"],
      allowed_tools: ["add"],
      chat_history: [] of Crig::Completion::Message,
    ).reason.kind.unknown_tool?.should be_true
  end
end
