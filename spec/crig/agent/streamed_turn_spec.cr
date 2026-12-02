require "../../spec_helper"

describe "StreamedTurnAssembler" do
  it "accumulates text and emits ingested events" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).text("hel")).size.should eq(1)
  end

  it "text accumulates across calls" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).text("hel"))
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).text("lo"))
    t1.aggregated_text.should eq("hello")
  end

  it "ingest handles reasoning items" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    r = Crig::Completion::Reasoning.new([Crig::Completion::ReasoningContent.summary("think")], "r1")
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).reasoning(r)).size.should eq(1)
  end

  it "returns InvalidToolCall for disallowed tool" do
    allowed = ["add"]
    t1 = Crig::StreamedTurnAssembler.new(allowed.to_set, allowed.to_set)
    fn = Crig::Completion::ToolFunction.new("subtract", JSON.parse(%({"x":1})))
    tc = Crig::Completion::ToolCall.new("call_1", fn)
    events = t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).tool_call(tc, "internal_1"))
    events.size.should eq(1)
    events.first.kind.should eq(Crig::StreamedTurnEventKind::InvalidToolCall)
  end

  it "finish passes raw choice through for plain text" do
    s = Set(String).new
    t1 = Crig::StreamedTurnAssembler.new(s, s)
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).text("hi"))
    final_choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text("hi"))
    turn = t1.finish(Crig::Operation::Completion.relayed_response(final_choice.to_a))
    turn.choice.size.should eq(1)
  end

  it "finish preserves the folded choice with reasoning, text and calls" do
    allowed = ["add"]
    t1 = Crig::StreamedTurnAssembler.new(allowed.to_set, allowed.to_set)
    r = Crig::Completion::Reasoning.new([Crig::Completion::ReasoningContent.summary("think")], "r1")
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).reasoning(r))
    fn = Crig::Completion::ToolFunction.new("add", JSON.parse(%({"x":1})))
    tc = Crig::Completion::ToolCall.new("call_1", fn)
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).tool_call(tc, "internal_1"))
    t1.ingest(Crig::StreamedAssistantContent(Crig::PromptResponse).text("answer"))

    final_choice = Crig::OneOrMany(Crig::Completion::AssistantContent).many([
      Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: r),
      Crig::Completion::AssistantContent.text("answer"),
      Crig::Completion::AssistantContent.tool_call("call_1", "add", JSON.parse(%({"x":1}))),
    ]) || raise "need two items"

    turn = t1.finish(Crig::Operation::Completion.relayed_response(final_choice.to_a, "msg_1"))
    turn.choice.to_a.should eq(final_choice.to_a)
    turn.message_id.should eq("msg_1")
  end
end
