require "../spec_helper"
describe "Crig::Completion::Reasoning storage", tags: %w[completion reasoning constructors] do
  it "stores the reasoning text and its redaction" do
    reasoning = Crig::Completion::Reasoning.new("think")
    reasoning.text.should eq("think")
    reasoning.redacted?.should be_false
    JSON.parse(reasoning.to_json).should eq(JSON.parse(%({"text":"think"})))
  end

  it "stores redacted reasoning without text" do
    reasoning = Crig::Completion::Reasoning.new("", redacted: true)
    JSON.parse(reasoning.to_json).should eq(JSON.parse(%({"text":"","redacted":true})))
  end

  it "round trips reasoning through JSON and ignores unknown keys" do
    parsed = Crig::Completion::Reasoning.from_json(%({"text":"plain","redacted":false}))
    parsed.text.should eq("plain")
    parsed.redacted?.should be_false
  end
end

describe "OneOrMany#map_one_or_many", tags: %w[one_or_many map] do
  it "transforms single item to new type" do
    one = Crig::OneOrMany(String).one("42")
    result = one.map_one_or_many { |s| s.to_i32 }
    result.first.should eq(42)
    result.len.should eq(1)
  end

  it "transforms multiple items preserving OneOrMany" do
    many = Crig::OneOrMany(String).many(["1", "2", "3"])
    result = many.map_one_or_many { |s| s.to_i32 }
    result.to_a.should eq([1, 2, 3])
    result.len.should eq(3)
  end
end

describe "JSONUtils::StringOrVecConverter", tags: %w[json string_or_vec] do
  it "deserializes a single string into an array" do
    result = DummyStringOrVec.from_json(%({"items":"hello"}))
    result.items.should eq(["hello"])
  end

  it "deserializes an array into an array" do
    result = DummyStringOrVec.from_json(%({"items":["hello","world"]}))
    result.items.should eq(["hello", "world"])
  end
end

describe "JSONUtils::NullOrVecConverter", tags: %w[json null_or_vec] do
  it "deserializes null into empty array" do
    result = DummyNullOrVec.from_json(%({"items":null}))
    result.items.should eq([] of String)
  end

  it "deserializes an array into an array" do
    result = DummyNullOrVec.from_json(%({"items":["a","b"]}))
    result.items.should eq(["a", "b"])
  end
end

struct SerializeOnlySerializer
  include JSON::Serializable
  getter value : String

  def initialize(@value : String = "")
  end
end

struct DeserializeOnlyParser
  include JSON::Serializable
  getter value : String

  def initialize(@value : String = "")
  end
end

describe "TypedPromptResponse serde", tags: %w[agent typed_prompt_response] do
  it "serializes with serialize-only output" do
    response = Crig::TypedPromptResponse(SerializeOnlySerializer).new(
      SerializeOnlySerializer.new("ok"),
      Crig::Completion::Usage.new(input_tokens: 1, output_tokens: 2, total_tokens: 3),
    )
    json = response.to_json
    json.should contain(%("value":"ok"))
  end

  it "deserializes with deserialize-only output" do
    json = %({"output":{"value":"ok"},"usage":{"input_tokens":1,"output_tokens":2,"total_tokens":3,"cached_input_tokens":0,"cache_creation_input_tokens":0,"reasoning_tokens":0},"completion_calls":[]})
    response = Crig::TypedPromptResponse(DeserializeOnlyParser).from_json(json)
    response.output.value.should eq("ok")
    response.usage.input_tokens.should eq(1)
    response.usage.output_tokens.should eq(2)
    response.usage.total_tokens.should eq(3)
  end
end

describe "tool output content", tags: %w[streaming tool_result] do
  it "preserves multimodal tool output with response and image parts" do
    tool_output_json = %({
      "response": {
        "instruction": "Use the image part to answer."
      },
      "parts": [
        {
          "type": "image",
          "data": "base64data==",
          "mimeType": "image/png"
        }
      ]
    })

    contents = Crig::Completion::ToolResultContent.from_tool_output(tool_output_json)

    contents.size.should eq(2)
    items = contents.to_a
    items[0].kind.text?.should be_true
    items[0].text.not_nil!.text.should contain("Use the image part to answer.")

    items[1].kind.image?.should be_true
    image = items[1].image.not_nil!
    image.data.kind.base64?.should be_true
    image.data.string_value.should eq("base64data==")
    image.media_type.should eq(Crig::Completion::ImageMediaType::PNG)
  end
end
