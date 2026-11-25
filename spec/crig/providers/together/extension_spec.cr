require "../../../spec_helper"

# Ported from `providers/together/extension/tests.rs` (upstream v0.44 #2750):
# Together AI's options as the body its Chat route encodes, its reserved-leaf
# walk, and its extras read from a reply built here (no Together recording
# exists).
#
# One upstream cell stays `missing` in **Phase 5**: it reads its extras off a
# response's `ReplyExtras` door, and the read is pinned here meanwhile.

private alias TogetherOptions = Crig::Providers::Together::TogetherOptions
private alias TogetherExtras = Crig::Providers::Together::TogetherExtras
private alias TogetherExtension = Crig::Providers::Together::Extension
private alias OpenAI = Crig::Providers::OpenAI

private TOGETHER_MODEL = "Qwen/Qwen3-235B-A22B-Thinking-2507"

private def together_chat
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::TOGETHER, "key").chat(TOGETHER_MODEL)
end

private def together_body(options : TogetherOptions, additional_params : JSON::Any? = nil)
  extension_body(together_chat, options, additional_params)
end

describe "Together AI's provider extension" do
  it "names its provider, its options and its extras" do
    TogetherExtension::PROVIDER.should eq("together")
    Crig::Providers::Registry::ProviderId.catalog(TogetherExtension::PROVIDER).should_not be_nil
    TogetherExtension::Options.new.provider.should eq(TogetherExtension::PROVIDER)
  end

  it "lands chat_template_kwargs at the top level" do
    body = together_body(TogetherOptions.new.chat_template_kwarg("enable_thinking", JSON.parse("false")))
    body["chat_template_kwargs"].not_nil!.to_json.should eq(%({"enable_thinking":false}))
  end

  it "lands top_k at the top level" do
    together_body(TogetherOptions.new.top_k(50))["top_k"].not_nil!.as_i.should eq(50)
  end

  it "lands min_p at the top level" do
    together_body(TogetherOptions.new.min_p(0.05))["min_p"].not_nil!.as_f.should eq(0.05)
  end

  it "lands repetition_penalty at the top level" do
    together_body(TogetherOptions.new.repetition_penalty(1.2))["repetition_penalty"].not_nil!.as_f.should eq(1.2)
  end

  it "lands safety_model at the top level" do
    options = TogetherOptions.new.safety_model("meta-llama/Meta-Llama-Guard-3-8B")
    together_body(options)["safety_model"].not_nil!.as_s.should eq("meta-llama/Meta-Llama-Guard-3-8B")
  end

  # Every option set at once writes no leaf a mapped option, the request or the
  # wire owns.
  it "writes no leaf the request or a mapped option owns" do
    options = TogetherOptions.new
      .chat_template_kwarg("enable_thinking", JSON.parse("true"))
      .top_k(1)
      .min_p(0.1)
      .repetition_penalty(1.0)
      .safety_model("guard")
    extension_assert_no_reserved_leaf([together_chat], options)
  end

  # No Together recording exists, so the reply is built here.
  it "reads a built reply's extras" do
    raw = JSON.parse(%({
      "warnings": [{"message": "max_tokens was reduced"}],
      "choices": [{"message": {"reasoning": "The user greets."}}]
    }))
    extras = TogetherExtras.from_reply("openai.chat", raw)
    extras.warnings.should eq([JSON.parse(%({"message": "max_tokens was reduced"}))])
    extras.reasoning.should eq("The user greets.")

    # A sparse reply reads nil throughout, and a field of the wrong shape is an
    # error.
    sparse = TogetherExtras.from_reply("openai.chat", JSON.parse("{}"))
    sparse.warnings.should be_nil
    sparse.reasoning.should be_nil
    expect_raises(JSON::ParseException) do
      TogetherExtras.from_reply("openai.chat", JSON.parse(%({"choices": [{"message": {"reasoning": 3}}]})))
    end
  end
end
