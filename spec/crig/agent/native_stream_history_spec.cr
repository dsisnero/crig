require "../../spec_helper"

private alias NSC = Crig::Completion

describe "native streamed turn history" do
  it "keeps the folded block order and every native field when validating tools" do
    reasoning = NSC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"reasoning","encrypted_content":"cipher"})))
    call = NSC::AssistantContent.tool_call("call_1", "lookup", JSON.parse("{}")).with_native(JSON.parse(%({"type":"function_call","call_id":"call_1","vendor":"kept"})))
    text = NSC::AssistantContent.text("answer").with_native(JSON.parse(%({"type":"message","id":"msg"})))
    opaque = NSC::AssistantContent.opaque(NSC::Opaque.new(JSON.parse(%({"type":"hosted"})), true))
    choice = [text, call, opaque, reasoning]
    assembler = Crig::StreamedTurnAssembler.new(Set{"lookup"}, Set{"lookup"})
    assembler.ingest(SpecNative.item(Crig::Streaming::StreamEvent.ended(
      SpecNative.part(0),
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning.reasoning.should_not be_nil))))
    tool_call = call.tool_call.should_not be_nil
    assembler.ingest(SpecNative.item(Crig::Streaming::StreamEvent.ended(
      SpecNative.part(1),
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: tool_call))))
    turn = assembler.finish(Crig::Operation::Completion.relayed_response(choice, "msg"))
    turn.choice.to_a.should eq(choice)
  end
end

describe "durable native run continuation" do
  it "retains pending call native identity, raw malformed input and the accepted history head across save/load" do
    item = JSON.parse(%({"type":"function_call","id":"fc","call_id":"call_1"}))
    content = NSC::AssistantContent.new(NSC::AssistantContent::Kind::ToolCall,
      tool_call: NSC::ToolCall.from_wire("call_1", NSC::ToolFunction.parse("lookup", "{not json"))).with_native(item)
    origin = NSC::Origin.new("openai.responses", "openai", "gpt-4o")
    response = NSC::CompletionResponse(JSON::Any).new([content], NSC::Usage.new, JSON::Any.new(nil), origin: origin)
    run = Crig::AgentRun.new(NSC::Message.user("q")).max_turns(2)
    run.next_step.call_model?.should be_true
    run.model_response(Crig::ModelTurn.new(choice: response.choice, allowed_tools: ["lookup"], response_metadata: response.metadata))
    restored = Crig::AgentRun.from_json(run.to_json)
    call = restored.next_step.calls.should_not be_nil
    call.first.tool_call.native.should eq(content.tool_call.try(&.native))
    call.first.tool_call.function.invalid_arguments.should eq("{not json")
    turn = restored.messages.last
    turn.origin.should eq(origin)
    turn.stop.should eq(NSC::StopReason.tool_use)
    turn.content.first.as(NSC::AssistantContent).native_item.should eq(item)
  end
end

describe "folded rollback ordering" do
  it "answers diagnostic calls in their reserved content order even when peers finished first" do
    invalid = NSC::ToolCall.from_wire("bad", NSC::ToolFunction.new("unknown", JSON.parse("{}")))
    peer = NSC::ToolCall.from_wire("peer", NSC::ToolFunction.new("lookup", JSON.parse("{}")))
    content = [invalid, peer].map { |call| NSC::AssistantContent.new(NSC::AssistantContent::Kind::ToolCall, tool_call: call) }
    response = Crig::Operation::Completion.relayed_response(content)
    partial = Crig::PartialStreamedTurn.new(pending_tool_calls: [peer], head: response.continued([] of NSC::AssistantContent), content: content)
    messages = partial.rollback_messages(invalid, "retry").should_not be_nil
    results = messages[1].content.to_a.map(&.as(NSC::UserContent)).compact_map(&.tool_result)
    results.map(&.call.wire).should eq(%w[bad peer])
    results.map { |result| result.content[0].text.try(&.text) }.should eq(["retry", Crig::Transcript::TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER])
  end
end

describe "native stream terminal edge cases" do
  it "keeps a legitimately empty folded choice without synthesizing a text block" do
    response = Crig::Operation::Completion.relayed_response([] of NSC::AssistantContent)
    assembler = Crig::StreamedTurnAssembler.new(Set(String).new, Set(String).new)
    turn = assembler.finish(response)
    turn.choice.should be_empty
    turn.head.should eq(response.head)
    partial = Crig::PartialStreamedTurn.new(
      head: response.continued([] of NSC::AssistantContent),
      content: [NSC::AssistantContent.text("")],
    )
    partial.assistant_message.should be_nil
  end

  it "rejects malformed structured-output arguments instead of returning their normalized object" do
    run = Crig::AgentRun.new(NSC::Message.user("q")).with_output_tool_name("answer")
    run.next_step.call_model?.should be_true
    call = NSC::AssistantContent.new(NSC::AssistantContent::Kind::ToolCall,
      tool_call: NSC::ToolCall.from_wire("call", NSC::ToolFunction.parse("answer", "{not json")))
    expect_raises(NSC::PromptError, /not a JSON object/) do
      run.model_response(Crig::ModelTurn.new(choice: [call], allowed_tools: ["answer"]))
    end
  end
end
