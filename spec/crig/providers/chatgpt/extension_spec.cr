require "../../../spec_helper"

# Ported from `providers/chatgpt/extension/tests.rs` (upstream v0.44 #2750):
# ChatGPT's one `"openai.responses"` section, writing no leaf the request or its
# generation options own, and its extras read from a terminal response object
# built here. Both upstream cells are whole in the port: neither needs the
# response's `ReplyExtras` door.

private alias ChatGptOptions = Crig::Providers::ChatGPT::ChatGptOptions
private alias ChatGptExtras = Crig::Providers::ChatGPT::ChatGptExtras
private alias ChatGptExtension = Crig::Providers::ChatGPT::Extension
private alias OpenAI = Crig::Providers::OpenAI

# The Responses wire the backend speaks, on ChatGPT's dialect.
private def chatgpt_wire
  OpenAI::OpenAIConfig.with_key(
    OpenAI::Wire::Dialects::CHATGPT, "token",
  ).responses(Crig::Providers::ChatGPT::GPT_5_4)
end

describe "ChatGPT's provider extension" do
  it "names its provider, its options and its extras" do
    ChatGptExtension::PROVIDER.should eq("chatgpt")
    Crig::Providers::Registry::ProviderId.catalog(ChatGptExtension::PROVIDER).should_not be_nil
    ChatGptExtension::Options.new.provider.should eq(ChatGptExtension::PROVIDER)
  end

  # The backend speaks only the Responses format, so the entry is one section
  # under that route's API — and none of the leaves the request or a mapped
  # option owns.
  it "writes a fully set section under the responses route" do
    options = ChatGptOptions.new
      .prompt_cache_key("conversation-1")
      .client_metadata("originator", "rig")
      .access_programs(OpenAI::AccessPrograms.cyber(OpenAI::CyberAccess::Standard))

    entry = Crig::Completion::Options::ProviderOptions.new.set(options)
    sections = entry.get(ChatGptExtension::PROVIDER).not_nil!
    sections.keys.should eq(["openai.responses"])
    written = sections["openai.responses"].as_h.not_nil!
    written["prompt_cache_key"].as_s.should eq("conversation-1")
    written["client_metadata"].as_h.not_nil!["originator"].as_s.should eq("rig")
    written["access_programs"].not_nil!.to_json.should eq(%({"cyber":"standard"}))

    %w[store model input instructions reasoning service_tier text].each do |reserved|
      written.has_key?(reserved).should be_false
    end

    # The section is written only where the route reads it: the wire states the
    # same API, and an unset option writes nothing at all.
    chatgpt_wire.describe.api.should eq("openai.responses")
    Crig::Completion::Options::ProviderOptions.new.set(ChatGptOptions.new).empty?.should be_true
  end

  # A terminal response with a message item reads its phase; the other fields
  # come from the envelope the OpenAI extension's extras read too.
  it "reads a message phase" do
    raw = JSON.parse(%({
      "service_tier": "priority",
      "output": [
        {"type": "reasoning", "id": "rs_1"},
        {"type": "message", "id": "msg_1", "phase": "commentary"},
        {"type": "message", "id": "msg_2"}
      ],
      "reasoning": {"effort": "high", "summary": "auto", "mode": "pro", "context": "current_turn"},
      "prompt_cache_retention": "24h",
      "incomplete_details": {"reason": "max_output_tokens"}
    }))
    extras = ChatGptExtras.from_reply("openai.responses", raw)
    extras.service_tier.should eq("priority")
    extras.reasoning_effort.should eq("high")
    extras.reasoning_summary.should eq("auto")
    extras.reasoning_mode.should eq("pro")
    extras.reasoning_context.should eq("current_turn")
    extras.prompt_cache_retention.should eq("24h")
    extras.incomplete_reason.should eq("max_output_tokens")

    phases = extras.phases.not_nil!
    phases.size.should eq(2)
    phases.first.id.should eq("msg_1")
    phases.first.phase.should eq("commentary")
    phases.last.id.should eq("msg_2")
    phases.last.phase.should be_nil

    # An output without a message reads nil, not an empty list.
    ChatGptExtras.from_reply(
      "openai.responses",
      JSON.parse(%({"output": [{"type": "reasoning", "id": "rs_1"}]})),
    ).phases.should be_nil
  end
end
