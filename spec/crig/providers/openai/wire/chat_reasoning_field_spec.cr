require "../../../../spec_helper"

private alias RF = Crig::Completion
private alias RFW = Crig::Providers::OpenAI::Wire

private def reasoning_field_target(
  provider : String,
  quirks : RFW::Chat::Quirks,
  base_url : String = "https://example.invalid/v1",
  model : String = "model",
) : RFW::Chat::ReplayTarget
  RFW::Chat::ReplayTarget.new(chat_wire_config(provider: provider, quirks: quirks, base_url: base_url).chat(model))
end

describe "Chat reasoning field" do
  it "reads the dialect's own field first" do
    # DeepSeek's quirk quotes `reasoning_content` without its host.
    reasoning_field_target("deepseek", RFW::Chat::Quirks.deepseek).reasoning_field("deepseek-chat").should eq("reasoning_content")
    # Xiaomi MiMo's registered dialect quotes it for every model.
    RFW::Chat::ReplayTarget.new(
      Crig::Providers::OpenAI::OpenAIConfig.with_key(RFW::Dialects::XIAOMIMIMO, "key").chat("mimo-v2-omni")
    ).reasoning_field("mimo-v2-omni").should eq("reasoning_content")
  end

  it "keeps a compatible configuration pointed at DeepSeek's host on its field" do
    reasoning_field_target("openai", RFW::Chat::Quirks.openai, base_url: "https://api.deepseek.com").reasoning_field("deepseek-chat").should eq("reasoning_content")
  end

  it "falls back to the catalog's field, then answers none" do
    # Moonshot's own row names the field, read through the vendor lookup.
    reasoning_field_target("together", RFW::Chat::Quirks.together).reasoning_field("kimi-k3").should eq("reasoning_content")
    # A model no row names carries none.
    reasoning_field_target("together", RFW::Chat::Quirks.together).reasoning_field("unlisted-model").should be_nil
  end

  it "writes the empty field onto an assistant message the dialect quotes" do
    target = reasoning_field_target("xiaomimimo", RFW::Chat::Quirks.xiaomimimo)
    request = RF::Request::CompletionRequest.new(
      chat_history: [RF::Message.user("q"), RF::Message.assistant(RF::AssistantMessage.new([RF::AssistantContent.text("answer")], RF::Origin.new("openai.chat", "xiaomimimo", "mimo-v2-omni")))],
    )
    messages = RFW::Chat::HistoryEncoder.new(target).messages(request)
    messages[1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":""})))
  end
end
