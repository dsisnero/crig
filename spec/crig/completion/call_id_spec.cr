require "../../spec_helper"

private alias CI = Crig::Completion

describe "pinned tagged call identities" do
  it "keeps provider and local variants distinct through JSON and equality" do
    provider = CI::CallId.from_wire("call_1")
    provider.local?.should be_false
    provider.provider.not_nil!.as_str.should eq("call_1")
    provider.wire.should eq("call_1")
    provider.to_json.should eq(%({"provider":"call_1"}))
    CI::CallId.from_json(provider.to_json).should eq(provider)
    local = CI::CallId.from_wire("")
    local.local?.should be_true
    local.provider.should be_nil
    UUID.new(local.wire).version.should eq(UUID::Version::V4)
    CI::CallId.from_json(local.to_json).should eq(local)
    CI::CallId.from_wire("").should_not eq(local)
    CI::CallId.from_wire(local.wire).should_not eq(local)
  end

  it "rejects untagged, empty provider and invalid local identities" do
    [%q("call_1"), %q({"provider":""}), %q({"local":"old-local"}), %q({}), %q({"provider":"a","local":"b"})].each do |json|
      expect_raises(Exception) { CI::CallId.from_json(json) }
    end
    CI::ProviderCallId.new("").should be_nil
    CI::ProviderCallId.new("call_1").not_nil!.to_json.should eq(%q("call_1"))
  end
  it "copies the exact local identity and function name into results and errors" do
    call = CI::ToolCall.from_wire("", CI::ToolFunction.new("add", JSON.parse("{}")))
    result = call.result([CI::ToolResultContent.text("3")])
    failed = call.error_result([CI::ToolResultContent.text("refused")])
    result.call.should eq(call.id)
    result.name.should eq("add")
    result.error?.should be_false
    failed.call.should eq(call.id)
    failed.name.should eq("add")
    failed.error?.should be_true
    CI::ToolResult.from_json(result.to_json).call.should eq(call.id)
    CI::ToolCall.from_json(call.to_json).id.should eq(call.id)
    JSON.parse(result.to_json).as_h.keys.sort.should eq(%w[call name content].sort)
    JSON.parse(failed.to_json)["is_error"].as_bool.should be_true
  end

  it "rejects the deleted dual-identity storage shape" do
    legacy = %({"id":{"origin":"explicit","id":"call_1"},"function":{"name":"add","arguments":{}}})
    expect_raises(Exception) { CI::ToolCall.from_json(legacy) }
    expect_raises(Exception) { CI::ToolResult.from_json(%({"id":"call_1","content":[]})) }
  end
end
