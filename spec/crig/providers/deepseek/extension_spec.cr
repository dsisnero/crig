require "../../../spec_helper"

# Ported from `providers/deepseek/extension/tests.rs` (upstream v0.44 #2750):
# DeepSeek's empty options and its extras. The options cell is a unit test — it
# has no typed option to record — and the extras read a recorded reply.
#
# Two upstream cells stay `missing`, both registered in Phase 5: the unary one
# reaches its extras through a response's `ReplyExtras` door (and asserts
# another provider's marker reads `None` off the same reply), and the streamed
# one is one of the nine streamed-extras parity cells.

private alias DeepSeekOptions = Crig::Providers::DeepSeek::DeepSeekOptions
private alias DeepSeekExtras = Crig::Providers::DeepSeek::DeepSeekExtras
private alias DeepSeekExtension = Crig::Providers::DeepSeek::Extension
private alias DeepSeek = Crig::Providers::DeepSeek

private DEEPSEEK_MODEL = DeepSeek::DEEPSEEK_FLASH

private def deepseek_wire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::DEEPSEEK, "key",
  ).chat(DEEPSEEK_MODEL)
end

describe "DeepSeek's provider extension" do
  it "names its provider, its options and its extras" do
    DeepSeekExtension::PROVIDER.should eq("deepseek")
    Crig::Providers::Registry::ProviderId.catalog(DeepSeekExtension::PROVIDER).should_not be_nil
    DeepSeekExtension::Options.new.provider.should eq(DeepSeekExtension::PROVIDER)
  end

  # It has no typed request option — thinking and its effort are generation
  # options — so an entry writes nothing and the body is the one without it.
  it "keeps empty options out of the body" do
    options = Crig::Completion::Options::ProviderOptions.new.set(DeepSeekOptions.new)
    options.empty?.should be_true

    with_options = extension_encoded_body(
      deepseek_wire,
      extension_request(DeepSeekOptions.new),
      Crig::Wire::Mode::Unary,
    )
    without = extension_encoded_body(
      deepseek_wire,
      Crig::Completion::Request::CompletionRequest.new([Crig::Completion::Message.user("hi")]),
      Crig::Wire::Mode::Unary,
    )
    with_options.should eq(without)
  end

  # Read from the recording the pinned corpus carries for the portability
  # matrix: the cache counters and the backend fingerprint are DeepSeek's own.
  it "reads a recorded reply's extras" do
    raw = JSON.parse(extension_recorded_reply("deepseek/portability_matrix/from_openai_responses"))
    extras = DeepSeekExtras.from_reply("openai.chat", raw)
    extras.prompt_cache_hit_tokens.should eq(256)
    extras.prompt_cache_miss_tokens.should eq(247)
    extras.reasoning_tokens.should eq(25)
    extras.system_fingerprint.should eq("aeb56401ca74e127821c4f9126dcb669")

    # A sparse reply reads nil rather than failing, and a field of the wrong
    # shape is an error.
    sparse = DeepSeekExtras.from_reply("openai.chat", JSON.parse("{}"))
    sparse.prompt_cache_hit_tokens.should be_nil
    sparse.system_fingerprint.should be_nil
    expect_raises(JSON::ParseException) do
      DeepSeekExtras.from_reply("openai.chat", JSON.parse(%({"usage": {"prompt_cache_hit_tokens": "many"}})))
    end
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so the
# extras of the recorded stream equal those of the recorded unary answer of the
# same prompt — its cache counters included.
describe "DeepSeek's extras on both transports" do
  it "reads the same extras from a recorded stream and its unary answer" do
    scenario = "followup_hunt_matrix/%s_stop_sequence_reaches_the_wire_and_stops_generation"
    read = ->(reply : Crig::Completion::CompletionResponse(JSON::Any)) do
      reply.extras(DeepSeekExtension::PROVIDER, DeepSeekExtras)
    end

    streamed = read.call(extension_streamed_reply(
      deepseek_wire,
      extension_recorded_stream("deepseek/followup_hunt_matrix/streaming_stop_sequence_reaches_the_wire_and_stops_generation"),
    )).not_nil!
    unary = read.call(extension_reply(
      deepseek_wire,
      extension_recorded_reply("deepseek/followup_hunt_matrix/blocking_stop_sequence_reaches_the_wire_and_stops_generation"),
    )).not_nil!

    streamed.should eq(unary)
    streamed.prompt_cache_hit_tokens.should_not be_nil
    streamed.prompt_cache_miss_tokens.should_not be_nil
  end
end
