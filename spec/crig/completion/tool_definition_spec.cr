require "../../spec_helper"

# A tool definition names the tool the model may call (upstream
# `completion/request.rs::ToolDefinition`, whose constructor takes a `ToolName`
# and therefore cannot be handed the empty string, #2600, #2613): a definition
# with no name is a tool the model can never call, so the port refuses it too
# where upstream does — at construction. A stored definition decodes through its
# plain `name` field upstream as well, so a document that already carries an
# empty name still loads and is refused only when a name is minted.
describe "a tool definition's name (v0.43)" do
  it "is never empty when the definition is built" do
    error = expect_raises(Crig::Completion::MessageError) do
      Crig::Completion::ToolDefinition.new("", "a tool", JSON.parse(%({"type":"object"})))
    end
    error.message.should eq("A tool definition name cannot be empty")
  end

  it "keeps the fields a definition carries" do
    definition = Crig::Completion::ToolDefinition.new(
      "lookup",
      "Look a value up",
      JSON.parse(%({"type":"object","properties":{}})),
    )

    definition.name.should eq("lookup")
    definition.description.should eq("Look a value up")
    definition.parameters["type"].as_s.should eq("object")
  end

  it "still loads a stored definition, which names its tool in a plain field" do
    stored = Crig::Completion::ToolDefinition.from_json(
      %({"name":"","description":"a tool","parameters":{"type":"object"}}),
    )

    # Upstream's `name` is a plain field on the struct, so a persisted document
    # that lost its name decodes rather than failing the whole restore.
    stored.name.should eq("")
  end
end
