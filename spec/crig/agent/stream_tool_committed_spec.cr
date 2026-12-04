require "../../spec_helper"

module Crig
  describe "StreamToolExecutionCommitted" do
    it "carries the executed calls and their results" do
      results = [Crig.spec_tool_result("tc1", "result1")]
      calls = [Completion::ToolCall.from_wire("tc1", Completion::ToolFunction.new("add", JSON.parse("{}")))]
      item = StreamToolExecutionCommitted.new(calls, results)
      item.calls.size.should eq(1)
      item.tool_results.size.should eq(1)
    end

    it "round-trips through properties" do
      results = [
        Crig.spec_tool_result("tc1", "out1"),
        Crig.spec_tool_result("tc2", "out2"),
      ]
      calls = results.compact_map(&.tool_result).map do |result|
        Completion::ToolCall.from_wire(result.call.wire, Completion::ToolFunction.new(result.name, JSON.parse("{}")))
      end
      item = StreamToolExecutionCommitted.new(calls, results)
      item.tool_results[0].tool_result.try(&.call.wire).should eq("tc1")
      item.tool_results[1].tool_result.try(&.call.wire).should eq("tc2")
      item.calls.map(&.id.wire).should eq(["tc1", "tc2"])
    end
  end
end
