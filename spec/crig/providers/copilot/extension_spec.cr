require "../../../spec_helper"

# Ported from `providers/copilot/extension/tests.rs` (upstream v0.44 #2750):
# Copilot's extras read from recorded replies on both routes. All three upstream
# cells now reach extras through the response door: the two unary cells live
# in completion/reply_extras_door_spec.cr, and the recorded-stream cell below
# closes the last separately-worded Phase 5 registration.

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

  # Upstream chat_extras_from_a_recorded_stream: the stream rebuilds the unary
  # document shape, including prompt filter verdicts, before extras reads it.
  it "reads prompt filter results from the recorded chat stream" do
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(
      Crig::Providers::OpenAI::Wire::Dialects::COPILOT, "tid=copilot-session-token",
    ).completion("gpt-4o")
    reply = extension_streamed_reply(
      wire,
      extension_recorded_stream("copilot/streaming/example_streaming_prompt"),
    )
    extras = reply.extras(CopilotExtension::PROVIDER, CopilotExtras).not_nil!
    extras.prompt_filter_results.not_nil!.first["prompt_index"].should eq(JSON.parse("0"))
  end
end
