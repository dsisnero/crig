require "../../../../support/anthropic_native"

private alias CA = AnthropicNative
private alias CO = Crig::Completion::Options

private def ca_request(count = 0, extra = false, cache = CO::CacheRetention::Short, params = JSON.parse("{}"))
  tools = (0...count).map { |index| JSON.parse({"name" => "cached_#{index}", "input_schema" => {"type" => "object"}, "cache_control" => {"type" => "ephemeral"}}.to_json) }
  tools << JSON.parse(%({"name":"final_uncached","input_schema":{"type":"object"}})) if extra
  fields = params.as_h.dup
  fields["tools"] = JSON::Any.new(tools) unless tools.empty?
  CA::C::Request::CompletionRequest.new(chat_history: [CA::C::Message.user("q")], preamble: "system", max_tokens: 64, options: CO::GenerationOptions.new.cache(cache), additional_params: JSON::Any.new(fields))
end

describe "Anthropic original portable cache budgets" do
  it "a_raw_top_level_marker_beats_the_cache_option" do
    body = CA.sent(ca_request(cache: CO::CacheRetention::Long, params: JSON.parse(%({"cache_control":{"type":"ephemeral","ttl":"5m"}}))))
    body["cache_control"].should eq(JSON.parse(%({"type":"ephemeral","ttl":"5m"})))
  end

  it "test_prompt_caching_automatic_mode_uses_reduced_marker_budget" do
    body = CA.sent(ca_request(3), CA.wire.with_prompt_caching)
    body["tools"].as_a.each { |tool| tool["cache_control"]["type"].as_s.should eq("ephemeral") }
    body["cache_control"]["type"].as_s.should eq("ephemeral")
    body["system"][0]["cache_control"]?.should be_nil
    body["messages"][0]["content"][0]["cache_control"]?.should be_nil
  end

  it "test_prompt_caching_automatic_mode_errors_when_final_tool_marker_has_no_budget" do
    expect_raises(Crig::EncodeError, /final non-deferred tool/) { CA.sent(ca_request(3, true), CA.wire.with_prompt_caching) }
  end

  it "test_automatic_caching_errors_when_explicit_tool_markers_exhaust_budget" do
    expect_raises(Crig::EncodeError, /Too many Anthropic tool/) { CA.sent(ca_request(4)) }
  end

  it "test_automatic_caching_1h_errors_with_explicit_five_minute_tool_marker" do
    expect_raises(Crig::EncodeError, /ttl `1h`/) { CA.sent(ca_request(1, cache: CO::CacheRetention::Long)) }
  end

  it "test_prompt_and_raw_top_level_automatic_caching_1h_uses_1h_generated_markers" do
    request = ca_request(extra: true, params: JSON.parse(%({"cache_control":{"type":"ephemeral","ttl":"1h"},"metadata":{"source":"test"}})))
    body = CA.sent(request, CA.wire.with_prompt_caching)
    body["tools"][0]["cache_control"].should eq(JSON.parse(%({"type":"ephemeral","ttl":"1h"})))
    body["system"][0]["cache_control"]["ttl"].as_s.should eq("1h")
    body["cache_control"]["ttl"].as_s.should eq("1h")
    body["metadata"]["source"].as_s.should eq("test")
    body["messages"][0]["content"][0]["cache_control"]?.should be_nil
  end
end
