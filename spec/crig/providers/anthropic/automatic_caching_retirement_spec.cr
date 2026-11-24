require "../../../spec_helper"

# v0.44 §12.1: `GenerationOptions::cache` fully replaces Anthropic's automatic
# caching, so the knobs that set it are deleted in the same release — there is
# never a second way to set the same thing. The manual doors stay: `prompt_caching`
# marks the conversation tail, and `with_static_prefix_cache_ttl` marks the static
# prefix, exactly as before.
describe "Anthropic's automatic-caching knobs (v0.44 §12.1)" do
  it "is deleted from the completion model" do
    client = Crig::Providers::Anthropic::Client.new("sk-test")
    model = Crig::Providers::Anthropic::CompletionModel.new(client, Crig::Providers::Anthropic::CLAUDE_3_5_HAIKU)

    model.responds_to?(:with_automatic_caching).should be_false
    model.responds_to?(:with_automatic_caching_1h).should be_false
    model.responds_to?(:automatic_caching?).should be_false
    model.responds_to?(:automatic_caching_ttl).should be_false

    # The manual door is unchanged (`with_static_prefix_cache_ttl` is the wire's).
    model.responds_to?(:with_prompt_caching).should be_true
    model.responds_to?(:with_static_prefix_cache_ttl).should be_false
  end

  it "is deleted from the Messages wire, and stays out of its stored form" do
    config = Crig::Providers::Anthropic::AnthropicConfig.new("sk-test")
    wire = config.completion("claude-haiku-4-5")

    wire.responds_to?(:with_automatic_caching).should be_false
    wire.responds_to?(:with_automatic_caching_1h).should be_false
    wire.responds_to?(:automatic_caching?).should be_false

    stored = JSON.parse(wire.to_json).as_h
    stored.has_key?("automatic_caching").should be_false
    stored.has_key?("automatic_caching_ttl").should be_false
    wire.responds_to?(:with_prompt_caching).should be_true
    wire.responds_to?(:with_static_prefix_cache_ttl).should be_true
  end

  # A raw top-level marker is the replacement for the deleted 1 h knob: it ranks
  # above anything the wire writes, and it still sets the TTL of the markers the
  # manual caching doors place.
  it "takes a 1-hour lifetime from a raw top-level marker" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
      .max_tokens(64_i64)
      .preamble("System prompt")
      .tool(
        Crig::Completion::ToolDefinition.new(
          "cached_tool",
          "A cached tool",
          JSON.parse(%({"type":"object","properties":{}})),
        ),
      )
      .additional_params(JSON.parse(%({"cache_control":{"type":"ephemeral","ttl":"1h"}})))
      .build
    params = Crig::Providers::Anthropic::AnthropicRequestParams.new(
      Crig::Providers::Anthropic::CLAUDE_SONNET_4_6,
      request,
      prompt_caching: true,
    )

    payload = Crig::Providers::Anthropic::AnthropicCompletionRequest.from_params(params).to_json_value

    payload["cache_control"]["ttl"].as_s.should eq("1h")
    payload["tools"].as_a.last["cache_control"]["ttl"].as_s.should eq("1h")
  end
end
