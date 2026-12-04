require "../../spec_helper"

module Crig::Completion
  describe UserContent, "tool result construction" do
    it "answers the call it copies: identity, executed name and content" do
      call = ToolCall.from_wire("call_1", ToolFunction.new("lookup", JSON.parse("{}")))
      r = UserContent.tool_result(call.id, "lookup", [ToolResultContent.text("hello world")])

      r.kind.tool_result?.should be_true
      tr = r.tool_result.not_nil!
      tr.call.should eq(call.id)
      tr.name.should eq("lookup")
      c = tr.content.first.as(ToolResultContent)
      c.text.not_nil!.text.should eq("hello world")
    end

    it "stores one tagged identity with no parallel call slots" do
      r = Crig.spec_tool_result("call_1", "result")
      tr = r.tool_result.not_nil!
      JSON.parse(tr.to_json)["call"].should eq(JSON.parse(%({"provider":"call_1"})))
      JSON.parse(tr.to_json).as_h.keys.sort.should eq(%w[call content name])
    end
  end
end
