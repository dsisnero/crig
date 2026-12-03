require "../../../../support/anthropic_native"

private alias GO = Crig::Completion::Options
private alias GA = AnthropicNative
private alias GD = Crig::Providers::Anthropic::Wire::Dialects

describe "Messages gateway option originals" do
  it "the_catalog_holds_each_models_thinking_facts" do
    haiku = GA::A.spec("claude-haiku-4-5-20251001").not_nil!
    haiku.reasoning.levels.should be_empty
    haiku.reasoning.budget.should_not be_nil
    haiku.reasoning.can_disable?.should be_true
    haiku.compat.adaptive_thinking?.should be_false
    opus = GA::A.spec("claude-opus-4-5").not_nil!
    opus.reasoning.levels.size.should eq(3)
    opus.compat.adaptive_thinking?.should be_false
    sonnet = GA::A.spec("claude-sonnet-4-6").not_nil!
    sonnet.compat.adaptive_thinking?.should be_true
    sonnet.reasoning.budget.should_not be_nil
    sonnet.reasoning.levels.should_not contain(GO::Effort::XHigh)
    opus48 = GA::A.spec("claude-opus-4-8").not_nil!
    opus48.reasoning.budget.should be_nil
    opus48.sampling.not_nil!.never?.should be_true
    GA::A.spec("claude-sonnet-5-5").not_nil!.compat.thinking_off.should eq("between_tools")
    GA::A.spec("claude-opus-5-5-20260101").not_nil!.reasoning.can_disable?.should be_false
    GA::A.spec("claude-fable-5").not_nil!.reasoning.can_disable?.should be_false
    GA::A.spec("claude-opus-5").not_nil!.reasoning.can_disable?.should be_true
    GA::A.spec("claude-opus-5-50").should be_nil
    GA::A.spec("custom-model").should be_nil
  end

  it "gateways_refuse_unverified_reasoning_and_pass_raw_keys_through" do
    [GD::ZAI, GD::MOONSHOT].each do |dialect|
      wire = GA.wire("gateway-model", dialect)
      error = expect_raises(Crig::EncodeError) { GA.sent(GA.request(GO::GenerationOptions.new.reasoning(GO::Effort::High)), wire) }
      error.provider_error.unsupported_option.not_nil!.option.should eq("reasoning")
      body = GA.sent(GA.request(params: JSON.parse(%({"thinking":{"type":"enabled"},"output_config":{"effort":"turbo"}}))), wire)
      body["thinking"].should eq(JSON.parse(%({"type":"enabled"})))
      body["output_config"]["effort"].as_s.should eq("turbo")
    end
  end

  it "minimax_places_block_markers_for_a_short_cache" do
    request = GA::C::Request::CompletionRequest.new(chat_history: [GA::C::Message.user("hi")], preamble: "Be brief.", max_tokens: 64, options: GO::GenerationOptions.new.cache(GO::CacheRetention::Short))
    wire = GA.wire("MiniMax-M2.7", GD::MINIMAX)
    body = GA.sent(request, wire)
    body["cache_control"]?.should be_nil
    body["system"][0]["cache_control"].should eq(JSON.parse(%({"type":"ephemeral"})))
    body["messages"][0]["content"][0]["cache_control"].should eq(JSON.parse(%({"type":"ephemeral"})))
    error = expect_raises(Crig::EncodeError) { GA.sent(GA.request(GO::GenerationOptions.new.cache(GO::CacheRetention::Long)), wire) }
    error.provider_error.unsupported_option.not_nil!.option.should eq("cache")
  end

  it "pins the verified MiniMax and Xiaomi cells and the implicit-cache gateways" do
    GA.sent(GA.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off)), GA.wire("MiniMax-M3", GD::MINIMAX))["thinking"]["type"].as_s.should eq("disabled")
    GA.sent(GA.request(GO::GenerationOptions.new.reasoning(GO::Effort::XHigh)), GA.wire("MiniMax-M3.1-flash", GD::MINIMAX))["output_config"]["effort"].as_s.should eq("xhigh")
    [GD::ZAI, GD::MOONSHOT, GD::XIAOMIMIMO].each do |dialect|
      [GO::CacheRetention::None, GO::CacheRetention::Short].each do |cache|
        GA.sent(GA.request(GO::GenerationOptions.new.cache(cache)), GA.wire("model", dialect))["cache_control"]?.should be_nil
      end
      expect_raises(Crig::EncodeError) { GA.sent(GA.request(GO::GenerationOptions.new.cache(GO::CacheRetention::Long)), GA.wire("model", dialect)) }
    end
    xiaomi = GA.wire("mimo-v2-pro", GD::XIAOMIMIMO)
    GA.sent(GA.request(GO::GenerationOptions.new.reasoning(GO::Reasoning.off).top_p(0.01).stop(["END"])), xiaomi)["stop_sequences"].should eq(JSON.parse(%(["END"])))
    expect_raises(Crig::EncodeError) { GA.sent(GA.request(GO::GenerationOptions.new.top_p(0.001)), xiaomi) }
  end
end
