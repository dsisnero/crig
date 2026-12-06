require "../../spec_helper"

# Upstream `json_utils/tests.rs::string_or_vec_shapes`: a string or one object
# is one item, a sequence is many, and null is an empty list. The element type
# is a block, not a string, because a bare object cannot decode into a string —
# which makes the bare-object arm structurally untestable with `Array(String)`.
private struct StringOrVecShapeBlock
  include JSON::Serializable

  getter text : String

  # The string shape, as the pinned `FromStr` reads it.
  def initialize(@text : String)
  end
end

private struct StringOrVecShapeHolder
  include JSON::Serializable

  @[JSON::Field(converter: Crig::JSONUtils::StringOrVecConverter(StringOrVecShapeBlock))]
  getter content : Array(StringOrVecShapeBlock)
end

private def string_or_vec_decode(json : String) : Array(StringOrVecShapeBlock)
  StringOrVecShapeHolder.from_json(json).content
end

private def string_or_vec_block(text : String) : StringOrVecShapeBlock
  StringOrVecShapeBlock.new(text)
end

describe "Crig::JSONUtils::StringOrVecConverter" do
  it "reads a bare object as one element" do
    string_or_vec_decode(%({"content":{"text":"hi"}})).should eq([string_or_vec_block("hi")])
  end

  it "reads a bare string as one element" do
    string_or_vec_decode(%({"content":"hi"})).should eq([string_or_vec_block("hi")])
  end

  it "reads an empty sequence as an empty list" do
    string_or_vec_decode(%({"content":[]})).should be_empty
  end

  # Load-bearing: OpenAI sends `"content": null` for a message that carries only
  # tool calls, so an empty list here keeps a normal reply decodable.
  it "reads null as an empty list" do
    string_or_vec_decode(%({"content":null})).should be_empty
  end
end
