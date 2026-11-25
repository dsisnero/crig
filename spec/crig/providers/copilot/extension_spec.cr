require "../../../spec_helper"

# Ported from `providers/copilot/extension/tests.rs` (upstream v0.44 #2750):
# Copilot's extras read from recorded replies on both routes. All three upstream
# cells reach their extras through a response's `ReplyExtras` door — one also
# asserts a foreign marker reads `None`, the third folds a recorded stream — so
# all three stay `missing` in **Phase 5**; what the port can pin today is the
# read itself, against the same recordings.

private alias CopilotOptions = Crig::Providers::Copilot::CopilotOptions
private alias CopilotExtras = Crig::Providers::Copilot::CopilotExtras
private alias CopilotExtension = Crig::Providers::Copilot::Extension

describe "Copilot's provider extension" do
  it "names its provider, its options and its extras" do
    CopilotExtension::PROVIDER.should eq("copilot")
    Crig::Providers::Registry::ProviderId.catalog(CopilotExtension::PROVIDER).should_not be_nil
    CopilotExtension::Options.new.provider.should eq(CopilotExtension::PROVIDER)
    # It has no typed request option — its intent is a header — so nothing is
    # written and the request carries no entry for it.
    CopilotExtension::Options.new.sections.should be_empty
    Crig::Completion::Options::ProviderOptions.new.set(CopilotExtension::Options.new).empty?.should be_true
  end

  # The Chat Completions recording: the billing object with its token details,
  # and the content filter's verdicts on the prompt.
  it "reads a chat recording's extras" do
    raw = JSON.parse(extension_recorded_reply("copilot/agent/completion_smoke"))
    extras = CopilotExtras.from_reply("openai.chat", raw)

    usage = extras.copilot_usage.not_nil!
    usage.total_nano_aiu.should eq(0)
    first = usage.token_details.not_nil!.first
    first.token_type.should eq("input")
    first.token_count.should eq(38)
    first.batch_size.should eq(1_000_000)
    first.cost_per_batch.should eq(0)

    filters = extras.prompt_filter_results.not_nil!
    filters.first.as_h.not_nil!["prompt_index"].as_i.should eq(0)
    filters.first.as_h.not_nil!["content_filter_results"].as_h.not_nil!.keys.sort!
      .should eq(%w[hate self_harm sexual violence])
  end

  # The Responses recording bills the same way and carries no prompt filter
  # verdicts, which reads nil rather than an empty list.
  it "reads a responses recording's extras" do
    raw = JSON.parse(extension_recorded_reply("copilot/reasoning_roundtrip/nonstreaming"))
    extras = CopilotExtras.from_reply("openai.responses", raw)

    usage = extras.copilot_usage.not_nil!
    usage.total_nano_aiu.should eq(726_775_000)
    usage.token_details.not_nil!.first.token_count.should eq(73)
    usage.token_details.not_nil!.first.cost_per_batch.should eq(175_000_000_000)
    extras.prompt_filter_results.should be_nil

    # A sparse reply reads nil throughout, and a field of the wrong shape is an
    # error.
    sparse = CopilotExtras.from_reply("openai.chat", JSON.parse("{}"))
    sparse.copilot_usage.should be_nil
    sparse.prompt_filter_results.should be_nil
    expect_raises(JSON::ParseException) do
      CopilotExtras.from_reply("openai.chat", JSON.parse(%({"copilot_usage": 3})))
    end
  end
end
