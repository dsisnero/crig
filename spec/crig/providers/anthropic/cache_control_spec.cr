require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "prompt cache controls" do
    it "uses a raw top-level TTL for streaming request cache breakpoints" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
        .preamble("System prompt")
        .max_tokens(64_i64)
        .tool(Crig::Completion::ToolDefinition.new("rig_tool", "A tool", JSON.parse(%({"type":"object","properties":{}}))))
        .additional_params(JSON.parse(%({"cache_control":{"type":"ephemeral","ttl":"1h"}})))
        .build

      payload = AnthropicCompletionRequest.from_params(
        AnthropicRequestParams.new(CLAUDE_SONNET_4_6, request, prompt_caching: true),
      ).to_json_value

      payload["cache_control"]["ttl"].as_s.should eq("1h")
      payload["tools"].as_a.first["cache_control"]["ttl"].as_s.should eq("1h")
      payload["system"].as_a.last["cache_control"]["ttl"].as_s.should eq("1h")
      payload["messages"].as_a.last["content"].as_s.should eq("hello")
    end

    it "marks the final provider tool when generated and provider tools are combined" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
        .max_tokens(64_i64)
        .tool(Crig::Completion::ToolDefinition.new("rig_tool", "A tool", JSON.parse(%({"type":"object","properties":{}}))))
        .additional_params(JSON.parse(%({"tools":[{"name":"provider_tool","description":"A provider tool","input_schema":{"type":"object"}}]})))
        .build

      payload = AnthropicCompletionRequest.from_params(
        AnthropicRequestParams.new(CLAUDE_SONNET_4_6, request, prompt_caching: true),
      ).to_json_value

      payload["tools"].as_a.size.should eq(2)
      payload["tools"].as_a.first["cache_control"]?.should be_nil
      payload["tools"].as_a.last["name"].as_s.should eq("provider_tool")
      payload["tools"].as_a.last["cache_control"]["type"].as_s.should eq("ephemeral")
    end

    it "rejects a raw TTL that conflicts with typed automatic caching" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
        .max_tokens(64_i64)
        .additional_params(JSON.parse(%({"cache_control":{"type":"ephemeral"}})))
        .build

      expect_raises(Crig::Completion::CompletionError, "conflicts with the typed automatic caching TTL") do
        AnthropicCompletionRequest.from_params(
          AnthropicRequestParams.new(
            CLAUDE_SONNET_4_6,
            request,
            automatic_caching: true,
            automatic_caching_ttl: CacheTtl::OneHour,
          ),
        )
      end
    end
  end
end
