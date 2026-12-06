require "../../spec_helper"

module Crig
  describe MultiTurnStreamItem do
    it "tool_execution_committed carries the executed call" do
      call = Completion::ToolCall.from_wire("tc1", Completion::ToolFunction.new("add", JSON.parse(%({"a":1}))))
      item = MultiTurnStreamItem.tool_execution_committed(call)
      item.kind.tool_execution_committed?.should be_true
      item.tool_call.try(&.id.wire).should eq("tc1")
      item.tool_call.try(&.function.name).should eq("add")
    end

    it "tool_call carries a model call the turn routes to execution" do
      call = Completion::ToolCall.from_wire("tc2", Completion::ToolFunction.new("lookup", JSON.parse("{}")))
      item = MultiTurnStreamItem.tool_call(call)
      item.kind.tool_call?.should be_true
      item.tool_call.try(&.id.wire).should eq("tc2")
    end

    it "tool_result carries the canonical result" do
      result = Completion::ToolResult.new(
        Completion::CallId.from_wire("tc3"), "add", [Completion::ToolResultContent.text("3")])
      item = MultiTurnStreamItem.tool_result(result)
      item.kind.tool_result?.should be_true
      item.tool_result.try(&.call.wire).should eq("tc3")
      item.tool_result.try(&.content.first.text.try(&.text)).should eq("3")
    end

    it "regular stream_item still works" do
      content = SpecNative.item(Crig::Streaming::StreamEvent.text(SpecNative.part(0), "hello"))
      item = MultiTurnStreamItem.stream_item(content)
      item.kind.stream_assistant_item?.should be_true
      item.assistant_item.try(&.event).try(&.text).should eq("hello")
    end
  end
end
