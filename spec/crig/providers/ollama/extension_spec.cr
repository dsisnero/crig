require "../../../support/ollama_native"

# Ported from `providers/ollama/extension/tests.rs` (upstream v0.44 #2750):
# Ollama's model parameters as the `options` object the merge writes, its
# top-level knobs, the raw-above-typed law, the reserved-leaf walk, and the
# extras read from a final record built here (no Ollama recording carries log
# probabilities — upstream's cell builds the same one).
#
private alias OllamaOptions = Crig::Providers::Ollama::OllamaOptions
private alias OllamaNative = Crig::Providers::Ollama::OllamaNative
private alias OllamaShared = Crig::Providers::Ollama::OllamaShared
private alias OllamaExtras = Crig::Providers::Ollama::OllamaExtras
private alias OllamaExtension = Crig::Providers::Ollama::Extension
private alias Ollama = Crig::Providers::Ollama

private OLLAMA_MODEL = "qwen3:8b"

private def ollama_wire(model : String = OLLAMA_MODEL)
  Ollama::OllamaConfig.new.native_completion(model)
end

private def ollama_body(options : OllamaOptions) : Crig::Completion::Options::FinalBody
  extension_body(ollama_wire, options)
end

# The `options` object the merge writes for `options`.
private def ollama_options_sent(options : OllamaOptions) : JSON::Any
  ollama_body(options)["options"].not_nil!
end

describe "Ollama's provider extension" do
  it "names its provider, its options and its extras" do
    OllamaExtension::PROVIDER.should eq("ollama")
    OllamaExtension::Options.new.provider.should eq(OllamaExtension::PROVIDER)

    # The same registered provider owns native and Compatibility sections.
    ollama_wire.describe.name.should eq(OllamaExtension::PROVIDER)
    Crig::Providers::Registry::ProviderId.catalog(OllamaExtension::PROVIDER).try(&.vendor).should eq("ollama")

    # The native section's key is the API the port's chat wire states.
    ollama_wire.describe.api.should eq("ollama.chat")
    OllamaExtension::Extras.from_reply("ollama.chat", JSON.parse("{}")).eval_count.should be_nil
  end

  it "sends keep_alive at the top level, as a duration or a count of seconds" do
    ollama_body(OllamaOptions.new.keep_alive(Ollama::KeepAlive.duration("5m")))["keep_alive"]
      .not_nil!.as_s.should eq("5m")
    ollama_body(OllamaOptions.new.keep_alive(Ollama::KeepAlive.seconds(-1_i64)))["keep_alive"]
      .not_nil!.as_i.should eq(-1)
  end

  it "puts num_ctx in options" do
    ollama_options_sent(OllamaOptions.new.num_ctx(4096_i64)).to_json.should eq(%({"num_ctx":4096}))
  end

  it "puts num_keep in options" do
    ollama_options_sent(OllamaOptions.new.num_keep(4_i64)).to_json.should eq(%({"num_keep":4}))
  end

  it "puts top_k in options" do
    ollama_options_sent(OllamaOptions.new.top_k(20_i64)).to_json.should eq(%({"top_k":20}))
  end

  it "puts min_p in options" do
    ollama_options_sent(OllamaOptions.new.min_p(0.05)).to_json.should eq(%({"min_p":0.05}))
  end

  it "puts repeat_penalty in options" do
    ollama_options_sent(OllamaOptions.new.repeat_penalty(1.1)).to_json.should eq(%({"repeat_penalty":1.1}))
  end

  it "puts repeat_last_n in options" do
    ollama_options_sent(OllamaOptions.new.repeat_last_n(-1_i64)).to_json.should eq(%({"repeat_last_n":-1}))
  end

  it "puts num_gpu in options" do
    ollama_options_sent(OllamaOptions.new.num_gpu(10_i64)).to_json.should eq(%({"num_gpu":10}))
  end

  it "puts num_thread in options" do
    ollama_options_sent(OllamaOptions.new.num_thread(8_i64)).to_json.should eq(%({"num_thread":8}))
  end

  # The parameters accumulate in one object, and an empty one is left out.
  it "collects the model parameters in one options object" do
    body = ollama_body(OllamaOptions.new.num_ctx(4096_i64).top_k(20_i64))
    body["options"].not_nil!.to_json.should eq(%({"num_ctx":4096,"top_k":20}))
    ollama_body(OllamaOptions.new)["options"].should be_nil
    Ollama::ModelOptions.new.empty?.should be_true
    Ollama::ModelOptions.new.num_gpu(1_i64).empty?.should be_false
  end

  it "sends logprobs at the top level, writing the false" do
    ollama_body(OllamaOptions.new.logprobs(true))["logprobs"].not_nil!.as_bool.should be_true
    ollama_body(OllamaOptions.new.logprobs(false))["logprobs"].not_nil!.as_bool.should be_false
  end

  it "sends top_logprobs at the top level" do
    ollama_body(OllamaOptions.new.top_logprobs(2_i64))["top_logprobs"].not_nil!.as_i.should eq(2)
  end

  # Upstream raw_beats_typed: exercise the real native wire, including the
  # options half which the old empty-base merge characterization could not see.
  it "lets raw parameters beat typed ones where the native daemon reads them" do
    request = extension_request(
      OllamaOptions.new.num_ctx(4096_i64).logprobs(true),
      additional_params: JSON.parse(%({"num_ctx":2048,"logprobs":false})),
    )
    encoded = ollama_wire.encode(request, Crig::Wire::Mode::Unary)
    body = JSON.parse(String.new(encoded.body.bytes.not_nil!))
    body["logprobs"].as_bool.should be_false
    body["options"].should eq(JSON.parse(%({"num_ctx":2048})))
  end

  # Every field set at once writes no leaf a mapped option or the request owns.
  it "writes no reserved leaf" do
    options = OllamaOptions.new
      .keep_alive(Ollama::KeepAlive.duration("5m"))
      .num_ctx(4096_i64)
      .num_keep(4_i64)
      .top_k(20_i64)
      .min_p(0.05)
      .repeat_penalty(1.1)
      .repeat_last_n(64_i64)
      .num_gpu(10_i64)
      .num_thread(8_i64)
      .logprobs(true)
      .top_logprobs(2_i64)
    extension_assert_no_reserved_leaf([ollama_wire, Ollama::OllamaConfig.new.completion(OLLAMA_MODEL)], options)
  end

  # Built here, not recorded: no Ollama recording carries log probabilities.
  it "reads a native reply's log probabilities" do
    raw = JSON.parse(%({
      "model": "qwen3:4b",
      "done": true,
      "done_reason": "stop",
      "eval_count": 1,
      "logprobs": [{
        "token": "Hi",
        "logprob": -0.25,
        "bytes": [72, 105],
        "top_logprobs": [{"token": "Hello", "logprob": -1.5, "bytes": [72]}]
      }]
    }))
    extras = OllamaExtras.from_reply("ollama.chat", raw)
    extras.done_reason.should eq("stop")
    extras.eval_count.should eq(1)
    logprob = extras.logprobs.not_nil!.first
    logprob.token.should eq("Hi")
    logprob.logprob.should eq(-0.25)
    logprob.bytes.should eq([72_i64, 105_i64])
    top = logprob.top_logprobs.not_nil!.first
    top.token.should eq("Hello")
    top.logprob.should eq(-1.5)
    top.bytes.should eq([72_i64])
    top.top_logprobs.should be_nil

    # A field of another shape is an error, as upstream's `Deserialize` makes it.
    expect_raises(JSON::ParseException) { OllamaExtras.from_reply("ollama.chat", JSON.parse(%({"eval_count": "x"}))) }
  end

  # The setter law: a field setter equals the section form it writes, and the
  # section keeps the two households apart.
  it "keeps the shared and native fields in their own sections" do
    sections = OllamaOptions.new.keep_alive(Ollama::KeepAlive.duration("5m")).num_ctx(4096_i64).sections
    sections["*"].not_nil!.to_json.should eq(%({"keep_alive":"5m"}))
    sections["ollama.chat"].not_nil!.to_json.should eq(%({"options":{"num_ctx":4096}}))
    OllamaOptions.new.sections["*"].not_nil!.as_h.not_nil!.should be_empty
    OllamaOptions.new.sections["ollama.chat"].not_nil!.as_h.not_nil!.should be_empty
    OllamaShared.new.keep_alive(Ollama::KeepAlive.seconds(0_i64)).keep_alive.not_nil!
      .kind.should eq(Ollama::KeepAlive::Kind::Seconds)
    OllamaNative.new.logprobs(false).logprobs.should be_false
  end
end

describe "Ollama provider options through both prepared APIs" do
  it "keep_alive_goes_top_level_on_both_routes" do
    options = OllamaOptions.new.keep_alive(Ollama::KeepAlive.duration("5m"))
    request = ::OllamaNative.request.provider_option(options)
    ::OllamaNative.sent(request)["keep_alive"].as_s.should eq("5m")
    ::OllamaNative.sent(request, Ollama::OllamaConfig.new.completion(OLLAMA_MODEL))["keep_alive"].as_s.should eq("5m")
    request = ::OllamaNative.request.provider_option(OllamaOptions.new.keep_alive(Ollama::KeepAlive.seconds(-1_i64)))
    ::OllamaNative.sent(request)["keep_alive"].as_i.should eq(-1)
  end

  it "model_options_join_the_request_options" do
    options = Crig::Completion::Options::GenerationOptions.new.seed(7_u64).top_p(0.9)
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("q")], temperature: 0.0, max_tokens: 64_i64, options: options).provider_option(OllamaOptions.new.num_ctx(4096_i64).top_k(20_i64))
    ::OllamaNative.sent(request)["options"].should eq(JSON.parse(%({"temperature":0.0,"num_predict":64,"seed":7,"top_p":0.9,"num_ctx":4096,"top_k":20})))
  end

  it "the_native_section_is_skipped_on_v1" do
    options = OllamaOptions.new.keep_alive(Ollama::KeepAlive.duration("5m")).num_ctx(4096_i64).num_keep(4_i64).top_k(20_i64).min_p(0.05).repeat_penalty(1.1).repeat_last_n(64_i64).num_gpu(10_i64).num_thread(8_i64).logprobs(true).top_logprobs(2_i64)
    request = ::OllamaNative.request.provider_option(options)
    body = ::OllamaNative.sent(request, Ollama::OllamaConfig.new.completion(OLLAMA_MODEL))
    %w[options num_ctx logprobs top_logprobs].each { |key| body.as_h.has_key?(key).should be_false }
    body["keep_alive"].as_s.should eq("5m")
  end
end
