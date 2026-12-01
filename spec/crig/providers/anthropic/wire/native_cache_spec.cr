require "../../../../spec_helper"

private alias ACC = Crig::Completion
private alias ACW = Crig::Providers::Anthropic::Wire

private def ac_body(wire, params)
  request = ACC::Request::CompletionRequest.new(chat_history: [ACC::Message.user("q")], preamble: "system", max_tokens: 32, additional_params: JSON.parse(params))
  JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "native Messages cache placement" do
  it "preserves explicit markers and budgets the prefix and tail" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6").with_prompt_caching
    params = %({"tools":[{"name":"a","cache_control":{"type":"ephemeral"}},{"name":"b","cache_control":{"type":"ephemeral"}},{"name":"c","cache_control":{"type":"ephemeral"}}]})
    body = ac_body(wire, params)
    body["tools"].as_a.each { |tool| tool["cache_control"]["type"].as_s.should eq("ephemeral") }
    body["system"][0]["cache_control"]["type"].as_s.should eq("ephemeral")
    body["messages"][0]["content"][0].as_h.has_key?("cache_control").should be_false
    expect_raises(Crig::EncodeError, /budget/) do
      ac_body(wire, %({"tools":[{"name":"a","cache_control":{"type":"ephemeral"}},{"name":"b","cache_control":{"type":"ephemeral"}},{"name":"c","cache_control":{"type":"ephemeral"}},{"name":"d","cache_control":{"type":"ephemeral"}},{"name":"e"}]}))
    end
  end

  it "skips deferred tools and marks the last eligible tool, then a user tail" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6").with_prompt_caching
    body = ac_body(wire, %({"tools":[{"name":"a","cache_control":null},{"name":"deferred","defer_loading":true}]}))
    body["tools"][0]["cache_control"]["type"].as_s.should eq("ephemeral")
    body["tools"][1].as_h.has_key?("cache_control").should be_false
    body["messages"][0]["content"][0]["cache_control"]["type"].as_s.should eq("ephemeral")
  end

  it "validates top markers and TTL order while keeping raw marker fields" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-sonnet-4-6").with_prompt_caching
    [%(true), %({"type":"other"}), %({"type":"persistent"}), %({"type":"ephemeral","ttl":"1d"}), %({"type":"ephemeral","ttl":"2h"})].each do |marker|
      expect_raises(Crig::EncodeError, /cache_control/) { ac_body(wire, %({"cache_control":#{marker}})) }
    end
    body = ac_body(wire, %({"cache_control":{"type":"ephemeral","ttl":"1h","future":true}}))
    body["cache_control"]["future"].as_bool.should be_true
    body["system"][0]["cache_control"]["ttl"].as_s.should eq("1h")
    body["messages"][0]["content"][0].as_h.has_key?("cache_control").should be_false
    expect_raises(Crig::EncodeError, /1h/) do
      ac_body(wire, %({"cache_control":{"type":"ephemeral","ttl":"1h"},"tools":[{"name":"a","cache_control":{"type":"ephemeral"}}]}))
    end
    expect_raises(Crig::EncodeError, /1-hour/) do
      ac_body(wire.with_static_prefix_cache_ttl(Crig::Providers::Anthropic::CacheTtl::FiveMinutes), %({"cache_control":{"type":"ephemeral","ttl":"1h"}}))
    end
  end
end
