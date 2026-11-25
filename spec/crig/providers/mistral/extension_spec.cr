require "../../../spec_helper"

# Ported from `providers/mistral/extension/tests.rs` (upstream v0.44 #2750):
# Mistral's shared section as the body its wire merges, its reserved-leaf walk,
# and its extras read from the recorded reply the upstream cell reads.
#
# Two upstream cells stay `missing`. `extras_from_a_unary_recording` reads its
# extras off a response's `ReplyExtras` door (**Phase 5**), and
# `extras_read_alike_from_a_recorded_stream` needs that door plus Phase 5's one
# `raw` shape. Both reads are pinned here meanwhile.
private alias MistralOptions = Crig::Providers::Mistral::MistralOptions
private alias MistralShared = Crig::Providers::Mistral::MistralShared
private alias MistralExtras = Crig::Providers::Mistral::MistralExtras
private alias MistralExtension = Crig::Providers::Mistral::Extension
private alias Mistral = Crig::Providers::Mistral
private alias OpenAI = Crig::Providers::OpenAI

# The model the upstream option cells encode against.
private MAGISTRAL = "magistral-medium-latest"

private def mistral_chat_wire(model : String = MAGISTRAL)
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::MISTRAL, "key").chat(model)
end

private def mistral_body(options : MistralOptions) : Crig::Completion::Options::FinalBody
  extension_body(mistral_chat_wire, options)
end

describe "Mistral's provider extension" do
  it "names its provider, its options and its extras" do
    MistralExtension::PROVIDER.should eq("mistral")
    Crig::Providers::Registry::ProviderId.catalog(MistralExtension::PROVIDER).should_not be_nil
    MistralExtension::Options.new.provider.should eq(MistralExtension::PROVIDER)

    # The shared section is keyed `*`, which every wire reads.
    mistral_chat_wire.describe.api.should eq("openai.chat")
    MistralExtension::Extras.from_reply("openai.chat", JSON.parse("{}")).service_tier.should be_nil
  end

  it "lands prompt_mode as reasoning" do
    mistral_body(MistralOptions.new.prompt_mode(Mistral::PromptMode::Reasoning))["prompt_mode"]
      .not_nil!.as_s.should eq("reasoning")
  end

  it "lands safe_prompt at the top level, writing the false" do
    mistral_body(MistralOptions.new.safe_prompt(true))["safe_prompt"].not_nil!.as_bool.should be_true
    mistral_body(MistralOptions.new.safe_prompt(false))["safe_prompt"].not_nil!.as_bool.should be_false
  end

  it "lands prompt_cache_key at the top level" do
    mistral_body(MistralOptions.new.prompt_cache_key("tenant-1"))["prompt_cache_key"]
      .not_nil!.as_s.should eq("tenant-1")
  end

  it "lands frequency_penalty at the top level" do
    mistral_body(MistralOptions.new.frequency_penalty(0.3))["frequency_penalty"]
      .not_nil!.as_f.should eq(0.3)
  end

  it "lands presence_penalty at the top level" do
    mistral_body(MistralOptions.new.presence_penalty(0.4))["presence_penalty"]
      .not_nil!.as_f.should eq(0.4)
  end

  it "lands prediction as a content prediction" do
    mistral_body(MistralOptions.new.prediction("draft"))["prediction"].not_nil!.to_json
      .should eq(%({"type":"content","content":"draft"}))
  end

  # Every option set at once writes no leaf a mapped option or the request owns.
  it "writes no leaf the request or a mapped option owns" do
    options = MistralOptions.new
      .prompt_mode(Mistral::PromptMode::Reasoning)
      .safe_prompt(false)
      .prompt_cache_key("k")
      .frequency_penalty(0.1)
      .presence_penalty(0.1)
      .prediction("p")
    extension_assert_no_reserved_leaf([mistral_chat_wire(MAGISTRAL), mistral_chat_wire(Mistral::MISTRAL_LARGE)],
      options)
  end

  # The upstream `extras_from_a_unary_recording` reads through a response's door;
  # its portable half is pinned here against the same recorded reply
  # (`mistral/multimodal_content/blocking_raw_model_sends_audio`) — a Voxtral turn
  # whose prompt carried 5 seconds of audio.
  it "reads a recorded reply's extras" do
    raw = JSON.parse(
      extension_recorded_reply("mistral/multimodal_content/blocking_raw_model_sends_audio"),
    )
    extras = MistralExtras.from_reply("openai.chat", raw)
    extras.service_tier.should eq("standard")
    extras.prompt_audio_seconds.should eq(5)
    extras.num_cached_tokens.should be_nil
    details = extras.prompt_tokens_details.not_nil!
    details.audio_tokens.should eq(375)
    details.cached_tokens.should eq(9)
  end

  # Each field setter replaces its own field, and a shared section set nothing
  # writes no entry at all.
  it "writes only the fields that are set, as the section" do
    sections = MistralOptions.new.safe_prompt(false).prediction("draft").sections
    sections["*"].not_nil!.to_json
      .should eq(%({"safe_prompt":false,"prediction":{"type":"content","content":"draft"}}))
    MistralOptions.new.sections["*"].not_nil!.as_h.not_nil!.should be_empty
    # Each setter leaves the others alone.
    set = MistralShared.new.safe_prompt(true).frequency_penalty(0.5)
    set.prompt_mode.should be_nil
    set.prompt_cache_key.should be_nil
    set.presence_penalty.should be_nil
    set.frequency_penalty.should eq(0.5)
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so the
# extras of the recorded stream equal those of the recorded unary answer of the
# same turn.
describe "Mistral's extras on both transports" do
  it "reads the same extras from a recorded stream and its unary answer" do
    streamed = extension_streamed_reply(
      mistral_chat_wire,
      extension_recorded_stream("mistral/history_survival_matrix/streaming"),
    ).extras(MistralExtension::PROVIDER, MistralExtras).not_nil!
    unary = extension_reply(
      mistral_chat_wire,
      extension_recorded_reply("mistral/history_survival_matrix/unary"),
    ).extras(MistralExtension::PROVIDER, MistralExtras).not_nil!

    streamed.service_tier.should eq(unary.service_tier)
    streamed.prompt_audio_seconds.should eq(unary.prompt_audio_seconds)
    streamed.num_cached_tokens.should eq(unary.num_cached_tokens)
    streamed.prompt_tokens_details.should_not be_nil
  end
end
