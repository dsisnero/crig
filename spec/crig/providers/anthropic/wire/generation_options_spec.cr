require "../../../../support/anthropic_native"

private alias AN = AnthropicNative
private alias AO = Crig::Completion::Options

describe "Anthropic pinned generation options on the native wire" do
  it "reasoning_takes_each_classes_documented_shape" do
    [{"claude-opus-4-6", AO::Effort::Max}, {"claude-opus-4-8", AO::Effort::XHigh}, {"claude-sonnet-5", AO::Effort::Low}, {"claude-opus-5-5", AO::Effort::Medium}, {"custom-model", AO::Effort::High}].each do |(model, effort)|
      body = AN.sent(AN.request(AO::GenerationOptions.new.reasoning(effort)), AN.wire(model))
      body["thinking"]["type"].as_s.should eq("adaptive")
      body["output_config"]["effort"].as_s.should eq(effort.to_wire)
    end
    body = AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::High)), AN.wire("claude-opus-4-5"))
    body["output_config"].should eq(JSON.parse(%({"effort":"high"})))
    body.as_h.has_key?("thinking").should be_false
    [{"claude-haiku-4-5", "disabled"}, {"claude-opus-5", "disabled"}, {"claude-sonnet-5-5", "between_tools"}].each do |(model, off)|
      AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Reasoning.off)), AN.wire(model))["thinking"].should eq(JSON.parse({"type" => off}.to_json))
    end
    AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Reasoning.budget(1024))), AN.wire("claude-opus-4-6"))["thinking"].should eq(JSON.parse(%({"type":"enabled","budget_tokens":1024})))
    [{"claude-opus-5-5", AO::Reasoning.off}, {"claude-fable-5", AO::Reasoning.off}, {"claude-haiku-4-5", AO::Reasoning.effort(AO::Effort::High)}, {"claude-opus-4-6", AO::Reasoning.effort(AO::Effort::XHigh)}, {"claude-opus-4-8", AO::Reasoning.effort(AO::Effort::Minimal)}, {"claude-opus-4-8", AO::Reasoning.budget(2048)}, {"claude-haiku-4-5", AO::Reasoning.budget(512)}, {"claude-haiku-4-5", AO::Reasoning.budget(4096)}].each do |(model, reasoning)|
      error = expect_raises(Crig::EncodeError) { AN.sent(AN.request(AO::GenerationOptions.new.reasoning(reasoning)), AN.wire(model)) }
      error.provider_error.unsupported_option.try(&.option).should eq("reasoning")
    end
  end

  it "legacy_models_refuse_an_effort_newer_ones_take_it" do
    %w[claude-sonnet-4-5 claude-haiku-4-5].each do |model|
      expect_raises(Crig::EncodeError) { AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::Max)), AN.wire(model)) }
    end
    %w[claude-opus-4-6 claude-sonnet-4-6 claude-opus-4-8 custom-model].each do |model|
      AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::Max)), AN.wire(model))["output_config"]["effort"].as_s.should eq("max")
    end
  end

  it "claude_4_0_and_4_1_refuse_an_effort_and_take_a_budget" do
    %w[claude-opus-4-0 claude-opus-4-1 claude-sonnet-4-0].each do |model|
      expect_raises(Crig::EncodeError) { AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::High)), AN.wire(model)) }
      body = AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Reasoning.budget(1024))), AN.wire(model))
      body["thinking"].should eq(JSON.parse(%({"type":"enabled","budget_tokens":1024})))
    end
  end

  it "claude_4_0_and_4_1_skip_an_effort_under_ignore" do
    %w[claude-opus-4-0 claude-opus-4-1 claude-sonnet-4-0].each do |model|
      body = AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::High).on_unsupported(AO::OnUnsupported::Ignore)), AN.wire(model))
      body.as_h.has_key?("thinking").should be_false
      body.as_h.has_key?("output_config").should be_false
    end
  end
end

describe "Anthropic merged generation options" do
  it "the_remaining_options_take_their_documented_cells" do
    base = AO::GenerationOptions.new
    AN.sent(AN.request(base.top_p(0.5)))["top_p"].as_f.should eq(0.5)
    expect_raises(Crig::EncodeError) { AN.sent(AN.request(base.top_p(0.5), temperature: 0.2)) }
    AN.sent(AN.request(base.stop(["END"])))["stop_sequences"].should eq(JSON.parse(%(["END"])))
    AN.sent(AN.request(base.service_tier(AO::ServiceTier::Auto)))["service_tier"].as_s.should eq("auto")
    [base.service_tier(AO::ServiceTier::Priority), base.service_tier(AO::ServiceTier::Flex), base.verbosity(AO::Verbosity::Low), base.seed(1_u64)].each do |options|
      expect_raises(Crig::EncodeError) { AN.sent(AN.request(options)) }
    end
    AN.sent(AN.request(base.parallel_tool_calls(false), tools: [AN.tool]))["tool_choice"].should eq(JSON.parse(%({"type":"auto","disable_parallel_tool_use":true})))
    AN.sent(AN.request(base.parallel_tool_calls(false), tools: [AN.tool], choice: AN::C::ToolChoice.required))["tool_choice"].should eq(JSON.parse(%({"type":"any","disable_parallel_tool_use":true})))
  end

  it "output_config_merges_effort_additional_params_and_the_schema_format_into_one_key" do
    high = AO::GenerationOptions.new.reasoning(AO::Effort::High)
    wire = AN.wire("claude-opus-5-5")
    body = AN.sent(AN.request(high, schema: AN.schema), wire)
    body["output_config"]["effort"].as_s.should eq("high")
    body["output_config"]["format"]["type"].as_s.should eq("json_schema")
    params = JSON.parse(%({"output_config":{"effort":"low","task_budget":{"tokens":1000}}}))
    body = AN.sent(AN.request(high, params, AN.schema), wire)
    body["output_config"]["effort"].as_s.should eq("low")
    body["output_config"]["task_budget"]["tokens"].as_i.should eq(1000)
    body["output_config"]["format"]["type"].as_s.should eq("json_schema")
    AN.sent(AN.request(params: JSON.parse(%({"output_config":{"effort":"max"}}))), wire)["output_config"].should eq(JSON.parse(%({"effort":"max"})))
    AN.sent(AN.request, wire).as_h.has_key?("output_config").should be_false
  end

  it "a_raw_output_format_is_above_the_schemas" do
    params = JSON.parse(%({"output_config":{"format":{"type":"json_schema","schema":{"additionalProperties":true}}}}))
    body = AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::High), params, AN.schema), AN.wire("claude-opus-5-5"))
    body["output_config"]["format"]["schema"]["additionalProperties"].as_bool.should be_true
    body["output_config"]["format"]["schema"]["properties"]["answer"]["type"].as_s.should eq("string")
    body["output_config"]["effort"].as_s.should eq("high")
  end

  it "thinking_merges_the_mapped_thinking_with_additional_params" do
    options = AO::GenerationOptions.new.reasoning(AO::Effort::High)
    params = JSON.parse(%({"thinking":{"display":"summarized","block_binding":{"prefix_mismatch_behavior":"error"}}}))
    AN.sent(AN.request(options, params), AN.wire("claude-opus-5-5"))["thinking"].should eq(JSON.parse(%({"type":"adaptive","display":"summarized","block_binding":{"prefix_mismatch_behavior":"error"}})))
    AN.sent(AN.request(options, JSON.parse(%({"thinking":{"type":"disabled"}}))), AN.wire("claude-opus-5-5"))["thinking"].should eq(JSON.parse(%({"type":"disabled"})))
  end

  it "adaptive_parameters_merge_schema_effort_tools_and_passthrough" do
    params = JSON.parse(%({"thinking":{"display":"omitted"},"output_config":{"custom_option":true},"tools":[{"type":"web_search_20250305","name":"web_search"}],"metadata":{"user_id":"test-only"}}))
    body = AN.sent(AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::Max), params, AN.schema))
    body["thinking"].should eq(JSON.parse(%({"type":"adaptive","display":"omitted"})))
    body["output_config"]["effort"].as_s.should eq("max")
    body["output_config"]["custom_option"].as_bool.should be_true
    body["output_config"]["format"]["schema"]["type"].as_s.should eq("object")
    body["tools"].as_a.size.should eq(1)
    body["metadata"]["user_id"].as_s.should eq("test-only")
  end

  it "a_streamed_body_is_the_unary_one_with_stream_set" do
    request = AN.request(AO::GenerationOptions.new.reasoning(AO::Effort::High), JSON.parse(%({"metadata":{"user_id":"test-only"}})), AN.schema)
    wire = AN.wire("claude-opus-4-8")
    unary = AN.sent(request, wire)
    unary.as_h["stream"] = JSON::Any.new(true)
    AN.sent(request, wire, true).should eq(unary)
  end

  it "a_cache_none_is_refused_when_the_wire_places_markers" do
    wire = AN.wire.with_prompt_caching
    request = AN.request(AO::GenerationOptions.new.cache(AO::CacheRetention::None))
    expect_raises(Crig::EncodeError) { AN.sent(request, wire) }
    AN.sent(request).as_h.has_key?("cache_control").should be_false
    request = AN.request(AO::GenerationOptions.new.cache(AO::CacheRetention::None).on_unsupported(AO::OnUnsupported::Ignore))
    AN.sent(request, wire).as_h.has_key?("cache_control").should be_false
  end

  it "raw_tools_count_for_parallel_tool_calls" do
    raw = JSON.parse(%({"tools":[{"name":"t","description":"d","input_schema":{"type":"object"}}]}))
    [AN.wire("claude-opus-4-6"), AN.wire("mimo-v2-flash", AN::A::Wire::Dialects::XIAOMIMIMO)].each do |wire|
      body = AN.sent(AN.request(AO::GenerationOptions.new.parallel_tool_calls(false), raw), wire)
      body["tool_choice"].should eq(JSON.parse(%({"type":"auto","disable_parallel_tool_use":true})))
      body["tools"].as_a.size.should eq(1)
    end
  end
end
