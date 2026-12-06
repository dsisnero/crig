require "../../../spec_helper"

# Ported from `providers/zai/extension/tests.rs` (upstream v0.44 #2750): Z.AI's
# one route section as the body its OpenAI-format wire merges, its reserved-leaf
# walk, its field-setter law, and its extras on both routes.
#
# Two upstream cells read their extras off a response's `ReplyExtras` door
# (**Phase 5**); their reads are pinned here meanwhile.
private alias ZaiOptions = Crig::Providers::ZAI::ZaiOptions
private alias ZaiChat = Crig::Providers::ZAI::ZaiChat
private alias ZaiThinking = Crig::Providers::ZAI::ZaiThinking
private alias ZaiExtras = Crig::Providers::ZAI::ZaiExtras
private alias ZaiExtension = Crig::Providers::ZAI::Extension
private alias ZAI = Crig::Providers::ZAI
private alias OpenAI = Crig::Providers::OpenAI
private alias Anthropic = Crig::Providers::Anthropic

private def zai_chat_wire(model : String = ZAI::GLM_4_6)
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::ZAI, "key").chat(model)
end

private def zai_messages_wire(model : String = ZAI::GLM_4_6)
  Anthropic::AnthropicConfig.with_key(Anthropic::Wire::Dialects::ZAI, "sk-test").completion(model)
end

private def zai_body(chat : ZaiChat) : Crig::Completion::Options::FinalBody
  extension_body(zai_chat_wire, ZaiOptions.new.chat(chat))
end

describe "Z.AI's provider extension" do
  # The section's key is the API each wire states, so the two are asserted
  # together: a route name spelled on one side only would never be read.
  it "names its provider, its options and its extras" do
    ZaiExtension::PROVIDER.should eq("zai")
    Crig::Providers::Registry::ProviderId.catalog(ZaiExtension::PROVIDER).should_not be_nil
    ZaiExtension::Options.new.provider.should eq(ZaiExtension::PROVIDER)

    zai_chat_wire.describe.api.should eq("openai.chat")
    zai_messages_wire.describe.api.should eq("anthropic.messages")
    ZaiExtension::Extras.from_reply(zai_chat_wire.describe.api.not_nil!, JSON.parse("{}"))
      .request_id.should be_nil
    ZaiExtension::Extras.from_reply(zai_messages_wire.describe.api.not_nil!, JSON.parse("{}"))
      .stop_reason.should be_nil
  end

  it "lands do_sample at the top level, writing the false" do
    zai_body(ZaiChat.new.do_sample(false))["do_sample"].not_nil!.as_bool.should be_false
    zai_body(ZaiChat.new.do_sample(true))["do_sample"].not_nil!.as_bool.should be_true
  end

  it "lands request_id at the top level" do
    zai_body(ZaiChat.new.request_id("req-1"))["request_id"].not_nil!.as_s.should eq("req-1")
  end

  it "lands user_id at the top level" do
    zai_body(ZaiChat.new.user_id("user-1"))["user_id"].not_nil!.as_s.should eq("user-1")
  end

  # upstream `clear_thinking_joins_the_mapped_thinking`
  it "joins clear_thinking to the mapped thinking" do
    request = extension_request(ZaiOptions.new.chat(ZaiChat.new.clear_thinking(false)))
      .options(Crig::Completion::Options::GenerationOptions.new.reasoning(
        Crig::Completion::Options::Reasoning.off,
      ))

    extension_encoded_body(zai_chat_wire, request, Crig::Wire::Mode::Unary)["thinking"]
      .should eq(JSON.parse(%({"type": "disabled", "clear_thinking": false})))
  end

  # The field sits beside the mapped type, never on it.
  it "nests clear_thinking under thinking" do
    zai_body(ZaiChat.new.clear_thinking(false))["thinking"].not_nil!.to_json
      .should eq(%({"clear_thinking":false}))
    # An empty thinking object is omitted, as upstream's `is_empty` skip does.
    zai_body(ZaiChat.new.user_id("u"))["thinking"].should be_nil
  end

  # Every option set at once writes no leaf a mapped option or the request owns.
  it "writes no leaf the request or a mapped option owns" do
    chat = ZaiChat.new
      .do_sample(true)
      .request_id("r")
      .user_id("u")
      .clear_thinking(true)
    extension_assert_no_reserved_leaf([zai_chat_wire(ZAI::GLM_4_6), zai_chat_wire("glm-5")],
      ZaiOptions.new.chat(chat))
  end

  # No Z.AI recording exists, so the reply is built here.
  it "reads a built chat reply's extras" do
    extras = ZaiExtras.from_reply("openai.chat", JSON.parse(%({"request_id": "req-9"})))
    extras.request_id.should eq("req-9")
    extras.stop_reason.should be_nil
  end

  # Built here too: no Z.AI Messages reply is recorded.
  it "reads the Messages stop fields" do
    reply = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "#{ZAI::GLM_4_6}", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "stop_sequence", "stop_sequence": "alpha",
      "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    extras = ZaiExtras.from_reply("anthropic.messages", reply)
    extras.stop_reason.should eq("stop_sequence")
    extras.stop_sequence.should eq("alpha")
    extras.request_id.should be_nil

    # Any other API reads an empty view rather than failing.
    other = ZaiExtras.from_reply("gemini.generate_content", JSON.parse(%({"request_id": "x"})))
    other.request_id.should be_nil
    other.stop_reason.should be_nil
  end

  # Each field setter equals its section form, as a value and as the sections it
  # writes.
  it "makes each field setter equal the section form" do
    pairs = [
      {ZaiOptions.new.do_sample(false), ZaiOptions.new.chat(ZaiChat.new.do_sample(false))},
      {ZaiOptions.new.request_id("r-1"), ZaiOptions.new.chat(ZaiChat.new.request_id("r-1"))},
      {ZaiOptions.new.user_id("u-1"), ZaiOptions.new.chat(ZaiChat.new.user_id("u-1"))},
      {ZaiOptions.new.clear_thinking(true), ZaiOptions.new.chat(ZaiChat.new.clear_thinking(true))},
      {ZaiOptions.new.user_id("u-1").clear_thinking(false),
       ZaiOptions.new.chat(ZaiChat.new.user_id("u-1").clear_thinking(false))},
    ]
    empty = ZaiOptions.new.sections
    pairs.each do |(short, long)|
      short.sections.should eq(long.sections)
      short.sections.should_not eq(empty)
      # The section writes its fields at the top level of `openai.chat`.
      short.sections["openai.chat"].not_nil!.as_h.not_nil!.should_not be_empty
    end

    ZaiOptions.new.sections["openai.chat"].not_nil!.as_h.not_nil!.should be_empty
    ZaiOptions.new.do_sample(false).sections["openai.chat"].not_nil!.to_json
      .should eq(%({"do_sample":false}))
    ZaiThinking.new.empty?.should be_true
    ZaiThinking.new.clear_thinking(false).empty?.should be_false
  end
end
