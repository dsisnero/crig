require "../../../support/anthropic_native"

describe "Anthropic strict tool schema root normalization" do
  it "inlines root references, merges sibling properties and preserves optionality" do
    schema = JSON.parse(%({"$ref":"#/$defs/Base","$defs":{"Base":{"type":"object","properties":{"x":{"type":"string"}},"required":["x"]}},"properties":{"y":{"type":"integer"}},"required":["y"],"description":"root"}))
    strict = Crig::Providers::Anthropic.sanitize_strict_tool_schema(schema)
    strict["type"].as_s.should eq("object")
    strict["$ref"]?.should be_nil
    strict["properties"].as_h.keys.sort.should eq(["x", "y"])
    strict["required"].as_a.map(&.as_s).should eq(["x", "y"])
    strict["description"].as_s.should eq("root")
    strict["additionalProperties"].as_bool.should be_false
  end

  it "flattens root allOf while transforming nested unions and supported array bounds" do
    schema = JSON.parse(%({"allOf":[{"type":"object","properties":{"a":{"oneOf":[{"type":"string"},{"type":"null"}]}}},{"properties":{"b":{"type":["array","null"],"items":{"type":"string"},"minItems":1}}}]}))
    strict = Crig::Providers::Anthropic.sanitize_strict_tool_schema(schema)
    strict["type"].as_s.should eq("object")
    strict["allOf"]?.should be_nil
    strict["properties"]["a"]["anyOf"].as_a.size.should eq(2)
    strict["properties"]["b"]["minItems"].as_i.should eq(1)
    strict["properties"]["b"]["items"]["type"].as_s.should eq("string")
  end
end
