require "../../spec_helper"

# Upstream `json_utils.rs::deserialize_json_string_or_value`: a provider field
# that may hold encoded JSON in a string reads as the text a caller can hand to
# the JSON parser, and null reads as no value.
describe "JSONUtils.deserialize_json_string_or_value" do
  # Upstream `json_string_or_value_string_passthrough`: the field already holds
  # a JSON-encoded string, taken verbatim.
  it "passes through a JSON-encoded string" do
    Crig::JSONUtils.deserialize_json_string_or_value(%q("{\"a\":1}")).should eq(%({"a":1}))
  end

  # Upstream `json_string_or_value_null_or_missing_is_none`: null and an absent
  # field are no value, never the text "null".
  it "answers none for null and for an absent field" do
    Crig::JSONUtils.deserialize_json_string_or_value("null").should be_nil
    Crig::JSONUtils.deserialize_json_string_or_value("").should be_nil
  end

  it "renders a value as compact JSON" do
    Crig::JSONUtils.deserialize_json_string_or_value(%({})).should eq("{}")
    Crig::JSONUtils.deserialize_json_string_or_value(%([1,2,3])).should eq("[1,2,3]")

    nested = Crig::JSONUtils.deserialize_json_string_or_value(%({"path":"/tmp","depth":2}))
    nested.should_not be_nil
    parsed = JSON.parse(nested.not_nil!)
    parsed["path"].as_s.should eq("/tmp")
    parsed["depth"].as_i.should eq(2)
  end
end
