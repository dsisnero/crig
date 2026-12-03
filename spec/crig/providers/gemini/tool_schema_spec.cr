require "../../../support/gemini_native"

describe "native Gemini tool schemas" do
  it "preserves no-argument, inline, nullable and referenced JSON schemas verbatim" do
    [JSON.parse(%({"type":"object","properties":{}})),
     JSON.parse(%({"type":"object","properties":{"name":{"type":"string"}},"required":["name"]})),
     JSON.parse(%({"type":"object","properties":{"destination":{"$ref":"#/$defs/Destination"}},"required":["destination"],"$defs":{"Destination":{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]}}})),
     JSON.parse(%({"type":"object","properties":{"nickname":{"type":["null","string"]}}})),
     JSON.parse(%({"type":"array","items":{"type":"string"}})),
     JSON.parse(%({"type":"array"}))].each do |schema|
      request = GeminiNative.request
      request.tools << Crig::Completion::ToolDefinition.new("lookup", "Looks up a destination", schema)
      declaration = GeminiNative.sent(request)["tools"][0]["functionDeclarations"][0]
      declaration["name"].as_s.should eq("lookup")
      declaration["parametersJsonSchema"].should eq(schema)
      declaration["parameters"]?.should be_nil
    end
  end
end
