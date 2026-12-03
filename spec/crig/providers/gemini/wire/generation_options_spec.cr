require "../../../../support/gemini_native"

private alias GN = GeminiNative
private alias GO = Crig::Completion::Options

describe "GenerateContent native generation options" do
  it "generate_content_reasoning_follows_the_models_thinking" do
    [{"gemini-2.5-flash", GO::Reasoning.off, JSON.parse(%({"thinkingBudget":0}))},
     {"gemini-2.5-pro", GO::Reasoning.budget(4096), JSON.parse(%({"thinkingBudget":4096}))},
     {"gemini-3.8-flash", GO::Reasoning.effort(GO::Effort::Low), JSON.parse(%({"thinkingLevel":"low"}))}].each do |(model, reasoning, expected)|
      GN.sent(GN.request(GO::GenerationOptions.new.reasoning(reasoning)), GN.wire(model))["generationConfig"]["thinkingConfig"].should eq(expected)
    end
    [{"gemini-3.8-flash", GO::Reasoning.effort(GO::Effort::Minimal)}, {"gemini-3.8-flash", GO::Reasoning.off}, {"gemini-3.8-flash", GO::Reasoning.effort(GO::Effort::XHigh)}, {"gemini-2.5-pro", GO::Reasoning.off}, {"gemini-2.5-pro", GO::Reasoning.budget(64)}, {"gemini-2.5-flash", GO::Reasoning.effort(GO::Effort::High)}].each do |(model, reasoning)|
      error = expect_raises(Crig::EncodeError) { GN.sent(GN.request(GO::GenerationOptions.new.reasoning(reasoning)), GN.wire(model)) }
      error.provider_error.unsupported_option.not_nil!.option.should eq("reasoning")
    end
  end
end

describe "GenerateContent original option cells" do
  it "generate_content_reasoning_agrees_with_validate" do
    checked = 0
    reasonings = [GO::Reasoning.off] + GO::Effort.values.reject(&.max?).map { |effort| GO::Reasoning.effort(effort) } + [0, 1024, 30_000].map { |tokens| GO::Reasoning.budget(tokens) }
    Crig::Catalog::Catalog.builtin.each do |row|
      next unless row.provider.vendor == "gcp.gemini"
      reasonings.each do |reasoning|
        options = GO::GenerationOptions.new.reasoning(reasoning)
        refused = false
        begin
          GN.sent(GN.request(options), GN.wire(row.id))
        rescue error : Crig::EncodeError
          error.provider_error.unsupported_option.not_nil!.option.should eq("reasoning")
          refused = true
        end
        refused.should eq(!row.validate(options).nil?), "#{row.id}: #{reasoning}"
        checked += 1
      end
    end
    checked.should be > 300
  end

  it "gemma_and_the_image_models_think_as_documented" do
    %w[gemma-4-26b-a4b-it gemma-4-31b-it].each do |model|
      GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off)), GN.wire(model))["generationConfig"]["thinkingConfig"].should eq(JSON.parse(%({"thinkingLevel":"minimal"})))
      GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Effort::High)), GN.wire(model))["generationConfig"]["thinkingConfig"].should eq(JSON.parse(%({"thinkingLevel":"high"})))
    end
    GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Effort::Low)), GN.wire("gemini-3-pro-image-preview"))["generationConfig"]["thinkingConfig"]["thinkingLevel"].as_s.should eq("low")
    GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off)), GN.wire("gemini-2.5-flash-image"))["generationConfig"]?.try(&.as_h?).try(&.["thinkingConfig"]?).should be_nil
  end

  it "a_versioned_gemini_id_takes_its_models_thinking" do
    GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off)), GN.wire("gemini-2.5-flash-preview-09-2025"))["generationConfig"]["thinkingConfig"]["thinkingBudget"].as_i.should eq(0)
    expect_raises(Crig::EncodeError) { GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.budget(100))), GN.wire("models/gemini-2.5-flash-lite-preview-06-17")) }
    %w[gemini-2.0-flash-001 gemini-1.5-pro-002].each do |model|
      GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off)), GN.wire(model))["generationConfig"]?.try(&.as_h?).try(&.["thinkingConfig"]?).should be_nil
    end
  end

  it "a_raw_generation_config_beats_the_typed_fields_and_keeps_the_rest" do
    body = GN.sent(GN.request(GO::GenerationOptions.new.top_p(0.5).seed(7_u64), params: JSON.parse(%({"generationConfig":{"temperature":0.9,"topK":3}})), temperature: 0.2, cap: 64_i64))
    body["generationConfig"].should eq(JSON.parse(%({"temperature":0.9,"maxOutputTokens":64,"topP":0.5,"seed":7,"topK":3})))
  end

  it "a_raw_null_generation_config_keeps_the_typed_fields" do
    body = GN.sent(GN.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off), params: JSON.parse(%({"generationConfig":null})), temperature: 0.2, cap: 64_i64, schema: JSON.parse(%({"type":"object"}))), GN.wire("gemini-2.5-flash"))
    body["generationConfig"].should eq(JSON.parse(%({"temperature":0.2,"maxOutputTokens":64,"responseMimeType":"application/json","responseJsonSchema":{"type":"object"},"thinkingConfig":{"thinkingBudget":0}})))
  end

  it "tiers_follow_the_route" do
    GN.sent(GN.request(GO::GenerationOptions.new.service_tier(GO::ServiceTier::Flex)))["serviceTier"].as_s.should eq("flex")
    GN.sent(GN.request(GO::GenerationOptions.new.service_tier(GO::ServiceTier::Auto)))["serviceTier"]?.should be_nil
    error = expect_raises(Crig::EncodeError) { GN.sent(GN.request(GO::GenerationOptions.new.seed(UInt32::MAX.to_u64))) }
    error.provider_error.unsupported_option.not_nil!.option.should eq("seed")
  end

  it "bounds seeds and stop counts and never silently drops an unsupported field" do
    GN.sent(GN.request(GO::GenerationOptions.new.seed(Int32::MAX.to_u64).stop(["1", "2", "3", "4", "5"])))["generationConfig"]["seed"].as_i64.should eq(Int32::MAX)
    [GO::GenerationOptions.new.seed(Int32::MAX.to_u64 + 1), GO::GenerationOptions.new.stop(["1", "2", "3", "4", "5", "6"]), GO::GenerationOptions.new.verbosity(GO::Verbosity::Low), GO::GenerationOptions.new.parallel_tool_calls(false), GO::GenerationOptions.new.cache(GO::CacheRetention::None), GO::GenerationOptions.new.cache(GO::CacheRetention::Long)].each do |options|
      expect_raises(Crig::EncodeError) { GN.sent(GN.request(options)) }
      GN.sent(GN.request(options.on_unsupported(GO::OnUnsupported::Ignore))).should eq(GN.sent)
    end
    GN.sent(GN.request(GO::GenerationOptions.new.cache(GO::CacheRetention::Short).parallel_tool_calls(true))).should eq(GN.sent)
  end
end
