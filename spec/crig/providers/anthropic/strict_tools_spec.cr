require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "strict tool schemas" do
    it "sanitizes generated schemas while preserving optional properties" do
      schema = JSON.parse(%({
        "type":"object",
        "additionalProperties":true,
        "properties":{
          "query":{"type":"string","minLength":2,"pattern":"^[a-z]+$","format":"uuid"},
          "options":{"type":"object","properties":{"limit":{"type":"integer","minimum":1}}}
        },
        "required":["query"]
      }))

      strict = Anthropic.sanitize_strict_tool_schema(schema)
      strict["additionalProperties"].as_bool.should be_false
      strict["required"].as_a.map(&.as_s).should eq(["query"])
      strict["properties"]["options"]["additionalProperties"].as_bool.should be_false
      strict["properties"]["options"]["required"]?.should be_nil
      strict["properties"]["query"]["format"].as_s.should eq("uuid")
      strict["properties"]["query"]["minLength"]?.should be_nil
      strict["properties"]["query"]["description"].as_s.should contain("minLength: 2")
    end

    it "applies strict mode only to generated tools" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
        .max_tokens(64_i64)
        .tool(Crig::Completion::ToolDefinition.new("lookup", "Lookup", JSON.parse(%({"type":"object","properties":{"query":{"type":"string"}}}))))
        .additional_params(JSON.parse(%({"tools":[{"type":"mcp_toolset","name":"remote_tools"}]})))
        .build

      payload = AnthropicCompletionRequest.from_params(
        AnthropicRequestParams.new(CLAUDE_3_5_SONNET, request, false, true),
      ).to_json_value

      payload["tools"][0]["strict"].as_bool.should be_true
      payload["tools"][0]["input_schema"]["additionalProperties"].as_bool.should be_false
      payload["tools"][1]["type"].as_s.should eq("mcp_toolset")
      payload["tools"][1]["strict"]?.should be_nil
    end

    it "exposes strict tools as an Anthropic model opt-in" do
      model = CompletionModel.make(Client.new("test-key"), CLAUDE_3_5_SONNET).with_strict_tools
      model.strict_tools?.should be_true
    end
  end
end
