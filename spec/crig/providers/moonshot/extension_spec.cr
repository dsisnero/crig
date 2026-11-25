require "../../../spec_helper"

# Ported from `providers/moonshot/extension/tests.rs` (upstream v0.44 #2750):
# Moonshot's one option on its OpenAI-format route, its reserved-leaf walk, its
# field-setter law, and its extras on both routes.
#
# Three upstream cells stay `missing`. `thinking_keep_joins_the_mapped_thinking`
# needs the mapped `Reasoning` type — Phase 11's read-through — and is registered
# there, with the merge half ported below as
# `writes thinking_keep into the thinking the request also writes`. The other two
# read their extras off a response's `ReplyExtras` door (the Messages one also
# checks a foreign marker) and are registered in Phase 5, with their reads pinned
# here.

private alias MoonshotOptions = Crig::Providers::Moonshot::MoonshotOptions
private alias MoonshotChat = Crig::Providers::Moonshot::MoonshotChat
private alias MoonshotExtras = Crig::Providers::Moonshot::MoonshotExtras
private alias MoonshotExtension = Crig::Providers::Moonshot::Extension
private alias ThinkingKeep = Crig::Providers::Moonshot::ThinkingKeep
private alias Moonshot = Crig::Providers::Moonshot
private alias OpenAI = Crig::Providers::OpenAI
private alias Anthropic = Crig::Providers::Anthropic

private def moonshot_chat_wire(model : String = Moonshot::KIMI_K3)
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::MOONSHOT, "key").chat(model)
end

private def moonshot_messages_wire(model : String = Moonshot::KIMI_K2_6)
  Anthropic::AnthropicConfig.with_key(Anthropic::Wire::Dialects::MOONSHOT, "sk-test").completion(model)
end

private def moonshot_options(chat : MoonshotChat) : MoonshotOptions
  MoonshotOptions.new.chat(chat)
end

describe "Moonshot's provider extension" do
  it "names its provider, its options and its extras" do
    MoonshotExtension::PROVIDER.should eq("moonshot")
    Crig::Providers::Registry::ProviderId.catalog(MoonshotExtension::PROVIDER).should_not be_nil
    MoonshotExtension::Options.new.provider.should eq(MoonshotExtension::PROVIDER)
  end

  # The typed `keep` joins the `thinking` object the request's own reasoning
  # writes, which is what the merge's deep object merge gives. That the wire maps
  # a `Reasoning` there is Phase 11's.
  it "writes thinking_keep into the thinking the request also writes" do
    options = moonshot_options(MoonshotChat.new.thinking_keep(ThinkingKeep::All))
    body = Crig::Completion::Options::FinalBody.request_params(moonshot_chat_wire(Moonshot::KIMI_K2_6), extension_request(options)) do |_input|
      # What the wire writes for `Reasoning::Off`.
      {"thinking" => JSON.parse(%({"type": "disabled"}))}
    end
    body["thinking"].not_nil!.to_json.should eq(%({"type":"disabled","keep":"all"}))
  end

  it "lands prompt_cache_key at the top level" do
    body = extension_body(moonshot_chat_wire, moonshot_options(MoonshotChat.new.prompt_cache_key("k")))
    body["prompt_cache_key"].not_nil!.as_s.should eq("k")
  end

  # Every option set at once writes no leaf a mapped option, the request or the
  # wire owns.
  it "writes no leaf the request or a mapped option owns" do
    options = moonshot_options(
      MoonshotChat.new.thinking_keep(ThinkingKeep::All).prompt_cache_key("k"),
    )
    extension_assert_no_reserved_leaf(
      [moonshot_chat_wire(Moonshot::KIMI_K2_6), moonshot_chat_wire(Moonshot::KIMI_K3)],
      options,
    )
  end

  # The Messages route takes none of the options: its section is keyed by the
  # OpenAI-format API, which is the one that reads it.
  it "keeps its options off the Messages route" do
    options = moonshot_options(
      MoonshotChat.new.thinking_keep(ThinkingKeep::All).prompt_cache_key("k"),
    )
    extension_body(moonshot_messages_wire, options).empty?.should be_true
    moonshot_messages_wire.describe.api.should_not eq("openai.chat")
    moonshot_chat_wire.describe.api.should eq("openai.chat")
  end

  # No Moonshot recording exists, so the reply is built here.
  it "reads a built chat reply's extras" do
    raw = JSON.parse(%({
      "choices": [{"usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}],
      "usage": {"prompt_tokens_details": {"cached_tokens": 0}}
    }))
    extras = MoonshotExtras.from_reply("openai.chat", raw)
    extras.choice_usage.not_nil!["total_tokens"].as_i.should eq(2)
    extras.prompt_tokens_details.not_nil!["cached_tokens"].as_i.should eq(0)
    extras.stop_reason.should be_nil
  end

  # Built here too: no Moonshot Messages reply is recorded. The stop fields come
  # through the reader the Anthropic family shares, and another API's document
  # reads an empty view rather than failing.
  it "reads the Messages stop fields" do
    reply = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "#{Moonshot::KIMI_K2_6}", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "stop_sequence", "stop_sequence": "alpha",
      "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    extras = MoonshotExtras.from_reply("anthropic.messages", reply)
    extras.stop_reason.should eq("stop_sequence")
    extras.stop_sequence.should eq("alpha")
    extras.choice_usage.should be_nil

    other = MoonshotExtras.from_reply("gemini.generate_content", JSON.parse("{}"))
    other.stop_reason.should be_nil
    other.choice_usage.should be_nil
  end

  # Each field setter equals the `chat` form, as a value and as the section it
  # writes.
  it "makes each field setter equal the section form" do
    pairs = [
      {MoonshotOptions.new.thinking_keep(ThinkingKeep::All),
       moonshot_options(MoonshotChat.new.thinking_keep(ThinkingKeep::All))},
      {MoonshotOptions.new.prompt_cache_key("session-7"),
       moonshot_options(MoonshotChat.new.prompt_cache_key("session-7"))},
      {MoonshotOptions.new.prompt_cache_key("session-7").thinking_keep(ThinkingKeep::All),
       moonshot_options(MoonshotChat.new.prompt_cache_key("session-7").thinking_keep(ThinkingKeep::All))},
    ]
    pairs.each do |(short, long)|
      short.sections.should eq(long.sections)
      short.sections["openai.chat"].as_h.not_nil!.empty?.should be_false
    end
  end
end
