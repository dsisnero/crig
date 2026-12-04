require "../../spec_helper"

describe Crig::Completion::ToolResult do
  it "stores a typed error flag, omits false and rejects malformed stored flags" do
    result = Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire("call"), "lookup", [Crig::Completion::ToolResultContent.text("failed")], error: true)
    JSON.parse(result.to_json)["is_error"].as_bool.should be_true
    Crig::Completion::ToolResult.from_json(result.to_json).should eq(result)
    normal = Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire("call"), "lookup", result.content)
    JSON.parse(normal.to_json).as_h.has_key?("is_error").should be_false
    ["null", "1", %q("true")].each do |flag|
      expect_raises(Crig::Completion::MessageError, /is_error/) do
        Crig::Completion::ToolResult.from_json(%({"call":{"provider":"call"},"name":"lookup","content":[],"is_error":#{flag}}))
      end
    end
  end
end
