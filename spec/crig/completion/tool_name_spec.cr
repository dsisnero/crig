require "../../spec_helper"

# A tool name that is never empty (upstream `completion/message/identity.rs`
# `ToolName` + `EmptyToolName`, #2689). Upstream builds one with
# `ToolName::new` and carries `#[serde(try_from = "String")]`, so a name that
# names nothing is refused both when it is built and when a stored document
# loads it. The marker type is the port's `MessageError`, as `EmptyCallId` is.
describe "a tool name (v0.44 #2689)" do
  it "is built from a name" do
    name = Crig::Completion::ToolName.new("add")

    name.as_str.should eq("add")
    name.to_s.should eq("add")
    name.should eq("add")
    name.should_not eq("lookup")
  end

  it "refuses the empty name when it is built" do
    error = expect_raises(Crig::Completion::MessageError) do
      Crig::Completion::ToolName.new("")
    end

    error.message.should eq("A tool name cannot be empty")
  end

  it "refuses the empty name when a stored name decodes" do
    # Upstream's `try_from` runs on every deserialize, so a stored name is
    # checked exactly like a built one.
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolName.from_json(%(""))
    end

    Crig::Completion::ToolName.from_json(%("lookup")).should eq("lookup")
  end

  it "round-trips as a bare JSON string" do
    name = Crig::Completion::ToolName.new("lookup")

    name.to_json.should eq(%("lookup"))
    Crig::Completion::ToolName.from_json(name.to_json).should eq(name)
  end

  it "is a value: equal names hash and sort alike" do
    first = Crig::Completion::ToolName.new("lookup")
    second = Crig::Completion::ToolName.new("lookup")
    other = Crig::Completion::ToolName.new("add")

    first.should eq(second)
    first.hash.should eq(second.hash)
    [first, second].to_set.size.should eq(1)
    (other < first).should be_true
    first.inspect.should eq(%(ToolName("lookup")))
  end
end
