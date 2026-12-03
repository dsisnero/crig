require "./support/anthropic_native"

describe "native Anthropic tool cache control" do
  it "retains explicit raw tool markers" do
    params = JSON.parse(%({"tools":[{"name":"search","description":"Search the web","input_schema":{"type":"object","properties":{}},"cache_control":{"type":"ephemeral"}}]}))
    tool = AnthropicNative.sent(AnthropicNative.request(params: params))["tools"][0]
    tool["name"].as_s.should eq("search")
    tool["cache_control"]["type"].as_s.should eq("ephemeral")
  end

  it "leaves unmarked generated tools unmarked" do
    tool = AnthropicNative.sent(AnthropicNative.request(tools: [AnthropicNative.tool("search")]))["tools"][0]
    tool["name"].as_s.should eq("search")
    tool["cache_control"]?.should be_nil
  end
end
