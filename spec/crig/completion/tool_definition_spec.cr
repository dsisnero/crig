require "../../spec_helper"

# A tool definition names the tool the model may call (upstream
# `completion/request.rs::ToolDefinition`, whose `name` is a `ToolName`, #2689):
# a definition with no name is a tool the model can never call, so the port
# refuses it where upstream does — at construction *and* when a stored document
# loads, because upstream's name field carries `#[serde(try_from = "String")]`.
describe "a tool definition's name (v0.44 #2689)" do
  it "is never empty when the definition is built" do
    error = expect_raises(Crig::Completion::MessageError) do
      Crig::Completion::ToolDefinition.new("", "a tool", JSON.parse(%({"type":"object"})))
    end
    error.message.should eq("A tool name cannot be empty")
  end

  it "keeps the fields a definition carries" do
    definition = Crig::Completion::ToolDefinition.new(
      "lookup",
      "Look a value up",
      JSON.parse(%({"type":"object","properties":{}})),
    )

    definition.name.should eq("lookup")
    definition.name.as_str.should eq("lookup")
    definition.description.should eq("Look a value up")
    definition.parameters["type"].as_s.should eq("object")
  end

  it "carries the name as a tool name on the wire" do
    definition = Crig::Completion::ToolDefinition.new(
      "lookup",
      "Look a value up",
      JSON.parse(%({"type":"object"})),
    )

    decoded = JSON.parse(definition.to_json)
    decoded["name"].as_s.should eq("lookup")
  end

  it "refuses a stored definition whose name is empty" do
    # v0.43's definition held a plain `String`, so a document that lost its name
    # still loaded. Upstream's name is a `ToolName` now, so the restore fails
    # instead of handing the model a tool it cannot call.
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolDefinition.from_json(
        %({"name":"","description":"a tool","parameters":{"type":"object"}}),
      )
    end
  end

  it "loads a stored definition that names its tool" do
    stored = Crig::Completion::ToolDefinition.from_json(
      %({"name":"lookup","description":"a tool","parameters":{"type":"object"}}),
    )

    stored.name.should eq("lookup")
    stored.description.should eq("a tool")
  end
end
