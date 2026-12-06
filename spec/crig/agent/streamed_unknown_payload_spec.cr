require "../../spec_helper"

# Upstream `run/streamed/tests.rs`: every unknown payload an assembler ingests
# has exactly one of two outcomes — excluded and counted because it is tagged
# assistant content that assembly would lose, or excluded quietly because it is
# a provider-native shape rig does not model. Every fixture below names its
# outcome, so a new shape has to decide one.
private def unknown_matrix_cases : Array(Tuple(String, JSON::Any, Bool))
  [
    # A bare object with text is a provider-native shape, not rig content.
    {"well-formed text", JSON.parse(%({"text": "hi"})), false},
    {"unknown-keyed text", JSON.parse(%({"text": "hi", "citations": ["stray"], "future": 1})), false},
    # Tagged assistant blocks are what a replayed transcript writes.
    {"tagged text", JSON.parse(%({"type": "text", "text": "hi"})), true},
    {"tagged call", JSON.parse(%({"type": "toolcall", "id": {"provider": "call_1"}, "function": {"name": "add", "arguments": {}}})), true},
    {"tagged image", JSON.parse(%({"type": "image", "data": {"type": "base64", "value": "aGk="}})), true},
    # Malformed metadata must not hide the loss of an otherwise valid text field.
    {"text with malformed native", JSON.parse(%({"text": "hi", "native": []})), true},
    {"tagged text with malformed native", JSON.parse(%({"type": "text", "text": "hi", "native": []})), true},
    # Provider-native frames stay quiet, even when they carry a text key.
    {"provider call", JSON.parse(%({"type": "web_search_call", "id": "ws_1"})), false},
    {"provider annotation", JSON.parse(%({"type": "output_text.annotation", "text": "hi"})), false},
    {"unmodeled text", JSON.parse(%({"text": 42})), false},
  ]
end

private def unknown_assembler : Crig::StreamedTurnAssembler
  Crig::StreamedTurnAssembler.new(Set(String).new, Set(String).new)
end

describe "a streamed turn's unknown payloads" do
  it "classifies every shape as excluded-and-counted or excluded-quietly" do
    cases = unknown_matrix_cases
    # Vacuity floor: an emptied fixture table must fail loudly.
    cases.should_not be_empty

    cases.each do |(name, payload, loses_content)|
      assembler = unknown_assembler
      events = assembler.ingest(SpecNative.unknown(payload))

      # An unknown payload is always forwarded, never assembled.
      events.size.should eq(1)
      events.first.kind.should eq(Crig::StreamedTurnEventKind::EmitIngested)
      assembler.aggregated_text.should eq("")
      assembler.excluded_assistant_content.should eq(loses_content ? 1 : 0)
      name.should_not be_empty
    end
  end

  it "leaves every provider-native shape quiet" do
    assembler = unknown_assembler
    unknown_matrix_cases.each do |(_, payload, loses_content)|
      assembler.ingest(SpecNative.unknown(payload)) unless loses_content
    end

    assembler.excluded_assistant_content.should eq(0)
  end

  it "keeps an ignored call out of the turn" do
    multiply = Crig::Completion::ToolCall.from_wire(
      "c1", Crig::Completion::ToolFunction.new("multiply", JSON.parse("{}")))
    assembler = Crig::StreamedTurnAssembler.new(Set{"add"}, Set{"add"})
    events = assembler.ingest(SpecNative.item(Crig::Streaming::StreamEvent.ended(
      SpecNative.part(0),
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: multiply))))
    invalid = events.first.invalid_tool_call.not_nil!

    assembler.resolve_pending_invalid(Crig::StreamedResolution.ignored).should be_empty

    response = Crig::Operation::Completion.relayed_response([
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: multiply),
    ] of Crig::Completion::AssistantContent)
    turn = assembler.finish(response)
    turn.choice.should be_empty
    invalid.tool_call.id.wire.should eq("c1")
  end
end
