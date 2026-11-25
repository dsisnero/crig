require "../../../spec_helper"

# Ported from `providers/minimax/extension/tests.rs` (upstream v0.44 #2750):
# MiniMax's two sections as the bodies their routes encode, its reserved-leaf
# walk, its field-setter law, and its extras on both routes.
#
# Two upstream cells stay `missing` in **Phase 5**: they read their extras off a
# response's `ReplyExtras` door (the Messages one also checks a foreign marker),
# and their reads are pinned here meanwhile.

private alias MiniMaxOptions = Crig::Providers::MiniMax::MiniMaxOptions
private alias MiniMaxChat = Crig::Providers::MiniMax::MiniMaxChat
private alias MiniMaxMessages = Crig::Providers::MiniMax::MiniMaxMessages
private alias MiniMaxExtras = Crig::Providers::MiniMax::MiniMaxExtras
private alias MiniMaxExtension = Crig::Providers::MiniMax::Extension
private alias MiniMax = Crig::Providers::MiniMax
private alias OpenAI = Crig::Providers::OpenAI
private alias Anthropic = Crig::Providers::Anthropic

private def minimax_chat_wire(model : String = MiniMax::MINIMAX_M2_7)
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::MINIMAX, "key").chat(model)
end

private def minimax_messages_wire(model : String = MiniMax::MINIMAX_M2_7)
  Anthropic::AnthropicConfig.with_key(Anthropic::Wire::Dialects::MINIMAX, "sk-test").completion(model)
end

private def minimax_options : MiniMaxOptions
  MiniMaxOptions.new
    .chat(MiniMaxChat.new.reasoning_split(true))
    .messages(MiniMaxMessages.new.metadata_user_id("u-1"))
end

describe "MiniMax's provider extension" do
  it "names its provider, its options and its extras" do
    MiniMaxExtension::PROVIDER.should eq("minimax")
    Crig::Providers::Registry::ProviderId.catalog(MiniMaxExtension::PROVIDER).should_not be_nil
    MiniMaxExtension::Options.new.provider.should eq(MiniMaxExtension::PROVIDER)
  end

  it "lands reasoning_split at the top level of its route" do
    body = extension_body(minimax_chat_wire, minimax_options)
    body["reasoning_split"].not_nil!.as_bool.should be_true
    # The Messages section is not on this route.
    body["metadata"].should be_nil
  end

  it "sends metadata_user_id on the Messages route" do
    body = extension_body(minimax_messages_wire, minimax_options)
    body["metadata"].not_nil!.to_json.should eq(%({"user_id":"u-1"}))
    body["reasoning_split"].should be_nil
  end

  # Every option set at once writes no leaf a mapped option, the request or
  # either wire owns.
  it "writes no leaf the request or a mapped option owns" do
    extension_assert_no_reserved_leaf(
      [
        minimax_chat_wire(MiniMax::MINIMAX_M2_7),
        minimax_chat_wire(MiniMax::MINIMAX_M2_5),
        minimax_chat_wire("MiniMax-M3"),
      ],
      minimax_options,
    )
  end

  # No MiniMax recording exists, so the reply is built here.
  it "reads a built chat reply's extras" do
    raw = JSON.parse(%({
      "choices": [{"message": {"reasoning_details": [{"type": "reasoning.text", "text": "hm"}]}}],
      "base_resp": {"status_code": 0, "status_msg": ""}
    }))
    extras = MiniMaxExtras.from_reply("openai.chat", raw)
    extras.reasoning_details.not_nil!.first.as_h.not_nil!["text"].as_s.should eq("hm")
    extras.base_resp.not_nil!["status_code"].as_i.should eq(0)
    extras.stop_reason.should be_nil
  end

  # Built here too: no MiniMax Messages reply is recorded.
  it "reads the Messages stop fields" do
    reply = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "#{MiniMax::MINIMAX_M2_7}", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "stop_sequence", "stop_sequence": "alpha",
      "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    extras = MiniMaxExtras.from_reply("anthropic.messages", reply)
    extras.stop_reason.should eq("stop_sequence")
    extras.stop_sequence.should eq("alpha")
    extras.reasoning_details.should be_nil

    other = MiniMaxExtras.from_reply("gemini.generate_content", JSON.parse("{}"))
    other.stop_reason.should be_nil
    other.base_resp.should be_nil
  end

  # Each field setter equals its section form, as a value and as the sections it
  # writes.
  it "makes each field setter equal the section form" do
    pairs = [
      {MiniMaxOptions.new.reasoning_split(true),
       MiniMaxOptions.new.chat(MiniMaxChat.new.reasoning_split(true))},
      {MiniMaxOptions.new.metadata_user_id("u-1"),
       MiniMaxOptions.new.messages(MiniMaxMessages.new.metadata_user_id("u-1"))},
      {MiniMaxOptions.new.reasoning_split(false).metadata_user_id("u-1"),
       MiniMaxOptions.new
         .chat(MiniMaxChat.new.reasoning_split(false))
         .messages(MiniMaxMessages.new.metadata_user_id("u-1"))},
    ]
    empty = MiniMaxOptions.new.sections
    pairs.each do |(short, long)|
      short.sections.should eq(long.sections)
      short.sections.should_not eq(empty)
    end
    # `false` is a set value: it is written.
    MiniMaxOptions.new.reasoning_split(false).sections["openai.chat"]
      .not_nil!.to_json.should eq(%({"reasoning_split":false}))
  end
end
