require "./support/anthropic_native"

describe "native Anthropic text concatenation" do
  it "joins adjacent text blocks without a newline" do
    response = AnthropicNative.decode([JSON.parse(%({"type":"text","text":"hello"})), JSON.parse(%({"type":"text","text":"world"}))])
    response.choice.compact_map(&.text.try(&.text)).join.should eq("helloworld")
  end

  it "does not fabricate text for a tool-only reply" do
    response = AnthropicNative.decode([JSON.parse(%({"type":"tool_use","id":"id1","name":"search","input":{}}))], "tool_use")
    response.choice.compact_map(&.text).should be_empty
  end
end
