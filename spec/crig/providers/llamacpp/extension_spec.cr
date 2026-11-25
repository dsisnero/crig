require "../../../spec_helper"

# Ported from `providers/llamacpp/extension/tests.rs` (upstream v0.44 #2750):
# llama.cpp's options as the body the merge writes through its own wire, and the
# timings a reply reports. The cells drive the provider layer, so the base builder
# is empty.
private alias LlamaOptions = Crig::Providers::LlamaCpp::LlamaCppOptions
private alias LlamaExtras = Crig::Providers::LlamaCpp::LlamaCppExtras
private alias LlamaFormat = Crig::Providers::LlamaCpp::ReasoningFormat

private def llamacpp_wire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP, "",
  ).completion("qwen3:4b")
end

private def llamacpp_body(options : LlamaOptions) : Crig::Completion::Options::FinalBody
  request = Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
  ).provider_option(options)
  Crig::Completion::Options::FinalBody.request_params(llamacpp_wire, request) do |_input|
    {} of String => JSON::Any
  end
end

describe "llama.cpp's provider extension" do
  it "writes every option at the top level, from the shared section" do
    body = llamacpp_body(
      LlamaOptions.new
        .chat_template_kwarg("enable_thinking", JSON::Any.new(true))
        .reasoning_format(LlamaFormat::DeepseekLegacy)
        .n_probs(3)
        .samplers(["top_k", "tfs_z", "typical_p"])
        .top_k(40)
        .min_p(0.05)
        .typical_p(0.9)
        .mirostat(2)
        .mirostat_tau(5.0)
        .mirostat_eta(0.1)
        .id_slot(1)
        .timings_per_token(true),
    )

    body["chat_template_kwargs"].not_nil!.as_h.not_nil!["enable_thinking"].as_bool.should be_true
    # `deepseek-legacy` is the one word that needs the kebab spelling.
    body["reasoning_format"].not_nil!.as_s.should eq("deepseek-legacy")
    body["n_probs"].not_nil!.as_i.should eq(3)
    body["samplers"].not_nil!.as_a.map(&.as_s).should eq(["top_k", "tfs_z", "typical_p"])
    body["top_k"].not_nil!.as_i.should eq(40)
    body["min_p"].not_nil!.as_f.should eq(0.05)
    body["typical_p"].not_nil!.as_f.should eq(0.9)
    body["mirostat"].not_nil!.as_i.should eq(2)
    body["mirostat_tau"].not_nil!.as_f.should eq(5.0)
    body["mirostat_eta"].not_nil!.as_f.should eq(0.1)
    body["id_slot"].not_nil!.as_i.should eq(1)
    body["timings_per_token"].not_nil!.as_bool.should be_true
  end

  it "leaves an unset option out, and writes a `false` one" do
    empty = llamacpp_body(LlamaOptions.new)
    %w[chat_template_kwargs reasoning_format n_probs samplers top_k min_p typical_p
      mirostat mirostat_tau mirostat_eta id_slot timings_per_token].each do |key|
      empty[key].should be_nil
    end

    # `false` is a set option, not an absent one.
    llamacpp_body(LlamaOptions.new.timings_per_token(false))["timings_per_token"]
      .not_nil!.as_bool.should be_false

    # Every reasoning format spells itself in kebab case.
    {
      LlamaFormat::None           => "none",
      LlamaFormat::Deepseek       => "deepseek",
      LlamaFormat::DeepseekLegacy => "deepseek-legacy",
      LlamaFormat::Auto           => "auto",
    }.each do |format, word|
      llamacpp_body(LlamaOptions.new.reasoning_format(format))["reasoning_format"]
        .not_nil!.as_s.should eq(word)
    end
  end

  it "reads the timings a reply reports, and refuses a wrong shape" do
    raw = JSON.parse(%({
      "timings": {
        "cache_n": 12, "prompt_n": 20, "prompt_ms": 8.5, "prompt_per_token_ms": 0.425,
        "prompt_per_second": 2352.9, "predicted_n": 40, "predicted_ms": 120.0,
        "predicted_per_token_ms": 3.0, "predicted_per_second": 333.3
      }
    }))

    extras = LlamaExtras.from_reply("openai.chat", raw)
    timings = extras.timings.not_nil!
    timings.cache_n.should eq(12)
    timings.prompt_n.should eq(20)
    timings.prompt_ms.should eq(8.5)
    timings.prompt_per_token_ms.should eq(0.425)
    timings.prompt_per_second.should eq(2352.9)
    timings.predicted_n.should eq(40)
    timings.predicted_ms.should eq(120.0)
    timings.predicted_per_token_ms.should eq(3.0)
    timings.predicted_per_second.should eq(333.3)

    # A reply with no timings, and a timings object missing a field, are both fine.
    LlamaExtras.from_reply("openai.chat", JSON.parse("{}")).timings.should be_nil
    sparse = LlamaExtras.from_reply("openai.chat", JSON.parse(%({"timings": {"prompt_n": 20}})))
      .timings.not_nil!
    sparse.prompt_n.should eq(20)
    sparse.prompt_ms.should be_nil

    # A field of the wrong shape is an error.
    expect_raises(JSON::ParseException) do
      LlamaExtras.from_reply("openai.chat", JSON.parse(%({"timings": {"prompt_ms": "slow"}})))
    end
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so a
# streamed reply's timings read as the unary answer of the same turn's do.
describe "llama.cpp's extras on both transports" do
  it "reads the same timings from a recorded stream and its unary answer" do
    streamed = extension_streamed_reply(
      llamacpp_wire,
      extension_recorded_stream("llamacpp/truncation_matrix/streaming_tool_call_cut_mid_arguments"),
    ).extras(Crig::Providers::LlamaCpp::Extension::PROVIDER, LlamaExtras).not_nil!.timings.not_nil!
    unary = extension_reply(
      llamacpp_wire,
      extension_recorded_reply("llamacpp/truncation_matrix/tool_call_cut_mid_arguments"),
    ).extras(Crig::Providers::LlamaCpp::Extension::PROVIDER, LlamaExtras).not_nil!.timings.not_nil!

    streamed.prompt_ms.should_not be_nil
    streamed.predicted_ms.should_not be_nil
    streamed.cache_n.should eq(unary.cache_n)
    streamed.prompt_n.should eq(unary.prompt_n)
    streamed.predicted_n.should eq(unary.predicted_n)
  end
end
