require "../../../../support/anthropic_native"

private alias DO = Crig::Providers::Anthropic::Wire

describe "Messages dialect wire originals" do
  it "every_dialect_posts_to_one_v1_messages" do
    DO::Dialects.all.each do |dialect|
      wire = AnthropicNative.wire("a-model", dialect)
      request = Crig::Operation::Completion.new.prepare(AnthropicNative.request, wire.describe)
      path = URI.parse(wire.encode(request, Crig::Wire::Mode::Unary).request.resource).path
      path.ends_with?("/v1/messages").should be_true
      path.scan("/v1").size.should eq(1)
      wire.tool_input_streaming.should eq(DO::ToolInputStreaming::Eager)
    end
  end

  it "a_dialect_base_url_is_normalized" do
    dialect = DO::Dialect.compatible("custom", "https://gateway.example/anthropic/v1/", "CUSTOM_API_KEY", nil)
    config = Crig::Providers::Anthropic::AnthropicConfig.with_key(dialect, "key")
    config.base_url.should eq("https://gateway.example/anthropic")
    wire = config.completion("a-model")
    path = URI.parse(wire.encode(AnthropicNative.request, Crig::Wire::Mode::Unary).request.resource).path
    path.should eq("/anthropic/v1/messages")
  end

  it "each_dialect_reads_images_on_its_vision_models" do
    [{DO::Dialects::ANTHROPIC, "claude-sonnet-4-6", true},
     {DO::Dialects::ZAI, "glm-4.6", false}, {DO::Dialects::ZAI, "glm-4.5-air", false}, {DO::Dialects::ZAI, "glm-4.5v", true}, {DO::Dialects::ZAI, "glm-4.6v-flash", true}, {DO::Dialects::ZAI, "glm-5v-turbo", true},
     {DO::Dialects::MOONSHOT, "kimi-k2-thinking", false}, {DO::Dialects::MOONSHOT, "kimi-k2-0905-preview", false}, {DO::Dialects::MOONSHOT, "moonshot-v1-8k", false}, {DO::Dialects::MOONSHOT, "moonshot-v1-8k-vision-preview", true}, {DO::Dialects::MOONSHOT, "kimi-k2.6", true}, {DO::Dialects::MOONSHOT, "kimi-k3", true},
     {DO::Dialects::MINIMAX, "MiniMax-M2.7", false}, {DO::Dialects::MINIMAX, "MiniMax-M3", true},
     {DO::Dialects::XIAOMIMIMO, "mimo-v2-flash", false}, {DO::Dialects::XIAOMIMIMO, "mimo-v2-pro", false}, {DO::Dialects::XIAOMIMIMO, "mimo-v2.5-pro", false}, {DO::Dialects::XIAOMIMIMO, "mimo-v2-omni", true}, {DO::Dialects::XIAOMIMIMO, "mimo-v2.5", true}, {DO::Dialects::XIAOMIMIMO, "mimo-v2.6-flash", true}].each do |(dialect, model, images)|
      accepts = AnthropicNative.wire("another-model", dialect).replay_target.accepts(model)
      accepts.user_images?.should eq(images)
      accepts.tool_result_images?.should eq(images)
      accepts.assistant_images?.should be_false
      accepts.tools?.should be_true
    end
  end
end
