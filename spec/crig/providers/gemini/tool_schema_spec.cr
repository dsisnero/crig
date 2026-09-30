require "../../../spec_helper"

private def gemini_tool_with_parameters(parameters : JSON::Any)
  tool = Crig::Completion::ToolDefinition.new("lookup", "Looks up a destination", parameters)
  Crig::Providers::Gemini::Tool.from_tool_definition(tool).function_declarations.first
end

describe "Gemini tool schema conversion" do
  it "omits parameters for no-argument tools" do
    declaration = gemini_tool_with_parameters(JSON.parse(%({"type":"object","properties":{}})))

    declaration.parameters.should be_nil
  end

  it "resolves local defs references before serializing a tool schema" do
    declaration = gemini_tool_with_parameters(JSON.parse(%({
      "type":"object","properties":{"destination":{"$ref":"#/$defs/Destination"}},
      "required":["destination"],"$defs":{"Destination":{
        "type":"object","properties":{"city":{"type":"string"}},"required":["city"]
      }}
    })))

    destination = declaration.parameters.not_nil!.properties.not_nil!["destination"]
    destination.type.should eq("object")
    destination.required.should eq(["city"])
  end

  it "converts nullable JSON Schema type arrays into Gemini nullable schemas" do
    declaration = gemini_tool_with_parameters(JSON.parse(%({
      "type":"object","properties":{"nickname":{"type":["null","string"]}}
    })))

    nickname = declaration.parameters.not_nil!.properties.not_nil!["nickname"]
    nickname.type.should eq("string")
    nickname.nullable.should be_true
  end
end
