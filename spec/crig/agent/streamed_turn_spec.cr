require "../../spec_helper"

private def turn_text(text : String, part : Int32 = 0)
  SpecNative.item(SpecNative::Event.text(SpecNative.part(part), text))
end

private def turn_call(call : Crig::Completion::ToolCall, part : Int32 = 0)
  SpecNative.item(SpecNative::Event.ended(
    SpecNative.part(part),
    Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: call)))
end

describe "StreamedTurnAssembler" do
  it "accumulates text and emits ingested events" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(turn_text("hel")).size.should eq(1)
  end

  it "text accumulates across calls" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(turn_text("hel"))
    t1.ingest(turn_text("lo"))
    t1.aggregated_text.should eq("hello")
  end

  it "aggregates reasoning text per part" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(SpecNative.item(SpecNative::Event.reasoning(SpecNative.part(0), "think")))
    t1.ingest(SpecNative.item(SpecNative::Event.reasoning(SpecNative.part(0), "ing")))
    t1.ingest(SpecNative.item(SpecNative::Event.reasoning(SpecNative.part(1), "other")))

    t1.aggregated_reasoning(0).should eq("thinking")
    t1.aggregated_reasoning(1).should eq("other")
    t1.aggregated_reasoning(2).should eq("")
  end

  it "returns InvalidToolCall for disallowed tool" do
    allowed = ["add"]
    t1 = Crig::StreamedTurnAssembler.new(allowed.to_set, allowed.to_set)
    fn = Crig::Completion::ToolFunction.new("subtract", JSON.parse(%({"x":1})))
    tc = Crig::Completion::ToolCall.from_wire("call_1", fn)
    events = t1.ingest(turn_call(tc))
    events.size.should eq(1)
    events.first.kind.should eq(Crig::StreamedTurnEventKind::InvalidToolCall)
  end

  it "holds an argument fragment of a disallowed call and streams an allowed one" do
    t1 = Crig::StreamedTurnAssembler.new(Set{"add"}, Set{"add"})

    t1.ingest(SpecNative.item(SpecNative::Event.start(SpecNative.part(0), SpecNative::PartKind::ToolCall, "add")))
      .first.kind.should eq(Crig::StreamedTurnEventKind::EmitIngested)
    t1.ingest(SpecNative.item(SpecNative::Event.arguments(SpecNative.part(0), %({"x":1}))))
      .first.kind.should eq(Crig::StreamedTurnEventKind::EmitToolCallDelta)

    t1.ingest(SpecNative.item(SpecNative::Event.start(SpecNative.part(1), SpecNative::PartKind::ToolCall, "subtract")))
      .first.kind.should eq(Crig::StreamedTurnEventKind::HoldToolCall)
    t1.ingest(SpecNative.item(SpecNative::Event.arguments(SpecNative.part(1), %({"x":1}))))
      .first.kind.should eq(Crig::StreamedTurnEventKind::HoldToolCall)
    t1.streaming_tool_name(1).should eq("subtract")
    t1.aggregated_arguments(1).should eq(%({"x":1}))
  end

  it "finish passes raw choice through for plain text" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(turn_text("hi"))
    final_choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text("hi"))
    turn = t1.finish(Crig::Operation::Completion.relayed_response(final_choice.to_a))
    turn.choice.size.should eq(1)
  end

  it "finish preserves the folded choice with reasoning, text and calls" do
    allowed = ["add"]
    t1 = Crig::StreamedTurnAssembler.new(allowed.to_set, allowed.to_set)
    r = Crig::Completion::Reasoning.new("think")
    fn = Crig::Completion::ToolFunction.new("add", JSON.parse(%({"x":1})))
    tc = Crig::Completion::ToolCall.from_wire("call_1", fn)
    t1.ingest(SpecNative.item(SpecNative::Event.ended(
      SpecNative.part(0), Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: r))))
    t1.ingest(turn_call(tc, part: 1))
    t1.ingest(turn_text("answer", part: 2))

    final_choice = Crig::OneOrMany(Crig::Completion::AssistantContent).many([
      Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: r),
      Crig::Completion::AssistantContent.text("answer"),
      Crig::Completion::AssistantContent.tool_call("call_1", "add", JSON.parse(%({"x":1}))),
    ]) || raise "need two items"

    turn = t1.finish(Crig::Operation::Completion.relayed_response(final_choice.to_a, "msg_1"))
    turn.choice.should eq(final_choice.to_a)
    turn.head.try(&.origin).try(&.response_id).should eq("msg_1")
  end
end
