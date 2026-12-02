require "../../../spec_helper"

# Ported from `providers/cohere/extension/tests.rs` (upstream v0.44 #2750):
# Cohere's two sections as the bodies their routes merge, the shared section's
# ceiling on raw parameters, the reserved-leaf walk, and the extras read from a
# native reply built here (no unary recording carries a tool plan or log
# probabilities — upstream's cell builds the same document).
#
# Original both-route and Auto-route cells are covered below through prepared requests.
private alias CohereOptions = Crig::Providers::Cohere::CohereOptions
private alias CohereShared = Crig::Providers::Cohere::CohereShared
private alias CohereNative = Crig::Providers::Cohere::CohereNative
private alias CohereExtras = Crig::Providers::Cohere::CohereExtras
private alias CohereExtension = Crig::Providers::Cohere::Extension
private alias Cohere = Crig::Providers::Cohere

private COHERE_MODEL = "command-a-03-2025"

private def cohere_wire(model : String = COHERE_MODEL)
  Cohere::NativeChat.new(Cohere::CohereConfig.new("key").with_base_url("http://127.0.0.1:9"), model)
end

private def cohere_body(options : CohereOptions) : Crig::Completion::Options::FinalBody
  extension_body(cohere_wire, options)
end

# Every field the native route reads, set at once.
private def cohere_every_field : CohereOptions
  CohereOptions.new
    .frequency_penalty(0.25)
    .presence_penalty(0.5)
    .citation_mode(Cohere::CitationMode::Accurate)
    .safety_mode(Cohere::SafetyMode::Strict)
    .priority(3_i64)
    .top_k(40_i64)
    .logprobs(true)
end

describe "Cohere's provider extension" do
  it "names its provider, its options and its extras" do
    CohereExtension::PROVIDER.should eq("cohere")
    CohereExtension::Options.new.provider.should eq(CohereExtension::PROVIDER)

    # The key must be the name the wire reports, or the merge never reads the
    # entry. It also has no `ProviderId` selection today — the release registers
    # Cohere as an OpenAI-shaped provider and this build serves it natively — so
    # the catalog drops the vendor's whole section; Phase 11's flip registers the
    # selection and the section joins (1,422 rows over 26 vendors → 1,492 over 28).
    cohere_wire.describe.name.should eq(CohereExtension::PROVIDER)
    Crig::Providers::Registry::ProviderId.catalog(CohereExtension::PROVIDER).should_not be_nil

    # The native section's key is the API the port's chat wire states.
    cohere_wire.describe.api.should eq("cohere.chat")
    CohereExtension::Extras.from_reply(cohere_wire.describe.api.not_nil!, JSON.parse("{}"))
      .id.should be_nil
  end

  it "sends the shared penalties through the shared section" do
    cohere_body(CohereOptions.new.frequency_penalty(0.25))["frequency_penalty"]
      .not_nil!.as_f.should eq(0.25)
    cohere_body(CohereOptions.new.presence_penalty(0.5))["presence_penalty"]
      .not_nil!.as_f.should eq(0.5)
  end

  it "lands the citation mode in citation_options" do
    cohere_body(CohereOptions.new.citation_mode(Cohere::CitationMode::Fast))["citation_options"]
      .not_nil!.to_json.should eq(%({"mode":"FAST"}))
  end

  it "sends the safety mode" do
    cohere_body(CohereOptions.new.safety_mode(Cohere::SafetyMode::Strict))["safety_mode"]
      .not_nil!.as_s.should eq("STRICT")
  end

  it "sends the priority" do
    cohere_body(CohereOptions.new.priority(3_i64))["priority"].not_nil!.as_i.should eq(3)
  end

  it "sends top_k as k" do
    body = cohere_body(CohereOptions.new.top_k(40_i64))
    body["k"].not_nil!.as_i.should eq(40)
    body["top_k"].should be_nil
  end

  it "sends logprobs, writing the false" do
    cohere_body(CohereOptions.new.logprobs(true))["logprobs"].not_nil!.as_bool.should be_true
    cohere_body(CohereOptions.new.logprobs(false))["logprobs"].not_nil!.as_bool.should be_false
  end

  # The native section's fields are in `cohere.chat` and the shared ones in `*`,
  # so a route that states another API reads only what it takes.
  it "keeps each field in the section of the route that reads it" do
    sections = cohere_every_field.sections
    sections["*"].not_nil!.as_h.not_nil!.keys.sort!.should eq(["frequency_penalty", "presence_penalty"])
    native = sections["cohere.chat"].not_nil!.as_h.not_nil!
    native.keys.sort!.should eq(["citation_options", "k", "logprobs", "priority", "safety_mode"])
    CohereOptions.new.sections["*"].not_nil!.as_h.not_nil!.should be_empty
    CohereOptions.new.sections["cohere.chat"].not_nil!.as_h.not_nil!.should be_empty
  end

  # Raw `additional_params` sit above the typed layer: the request's own value
  # wins on the same leaf.
  it "lets raw parameters beat the typed ones" do
    request = extension_request(
      cohere_every_field,
      additional_params: JSON.parse(%({"k": 3, "frequency_penalty": 0.9})),
    )
    body = Crig::Completion::Options::FinalBody.request_params(cohere_wire, request) do |_input|
      {} of String => JSON::Any
    end
    body["k"].not_nil!.as_i.should eq(3)
    body["frequency_penalty"].not_nil!.as_f.should eq(0.9)
  end

  # Every field set at once writes no leaf a mapped option or the request owns.
  it "writes no reserved leaf" do
    extension_assert_no_reserved_leaf([cohere_wire], cohere_every_field)
  end

  # Built here, not recorded: no unary Cohere recording carries a tool plan or
  # log probabilities.
  it "reads a native reply's tool plan and log probabilities" do
    raw = JSON.parse(%({
      "id": "r-1",
      "finish_reason": "TOOL_CALL",
      "message": {"role": "assistant", "tool_plan": "I will look it up.", "tool_calls": []},
      "usage": {
        "billed_units": {"input_tokens": 12, "output_tokens": 4, "search_units": 1},
        "tokens": {"input_tokens": 300, "output_tokens": 9},
        "cached_tokens": 128
      },
      "logprobs": [{"token_ids": [1, 2], "text": "Hi", "logprobs": [-0.1, -0.2]}]
    }))
    extras = CohereExtras.from_reply("cohere.chat", raw)
    extras.id.should eq("r-1")
    extras.finish_reason.should eq("TOOL_CALL")
    extras.tool_plan.should eq("I will look it up.")

    billed = extras.billed_units.not_nil!
    billed.input_tokens.should eq(12.0)
    billed.output_tokens.should eq(4.0)
    billed.search_units.should eq(1.0)
    billed.classifications.should be_nil

    tokens = extras.tokens.not_nil!
    tokens.input_tokens.should eq(300.0)
    tokens.output_tokens.should eq(9.0)
    extras.cached_tokens.should eq(128.0)

    logprob = extras.logprobs.not_nil!.first
    logprob.token_ids.should eq([1_i64, 2_i64])
    logprob.text.should eq("Hi")
    logprob.logprobs.should eq([-0.1, -0.2])

    # A field of another shape is an error, as upstream's `Deserialize` makes it.
    expect_raises(JSON::ParseException) { CohereExtras.from_reply("cohere.chat", JSON.parse(%({"id": 7}))) }
  end
end

describe "Cohere extension original route cells" do
  it "frequency_penalty_goes_to_both_routes" do
    [Cohere::ChatRoute::Native, Cohere::ChatRoute::Compatibility].each do |route|
      ::CohereNative.sent(extension_request(CohereOptions.new.frequency_penalty(0.25)), route)[1]["frequency_penalty"].as_f.should eq(0.25)
    end
  end

  it "presence_penalty_goes_to_both_routes" do
    [Cohere::ChatRoute::Native, Cohere::ChatRoute::Compatibility].each do |route|
      ::CohereNative.sent(extension_request(CohereOptions.new.presence_penalty(0.5)), route)[1]["presence_penalty"].as_f.should eq(0.5)
    end
  end

  it "the_native_section_goes_only_to_the_native_route" do
    request = extension_request(cohere_every_field)
    [Cohere::ChatRoute::Auto, Cohere::ChatRoute::Compatibility].each do |route|
      body = ::CohereNative.sent(request, route)[1]
      %w[citation_options safety_mode priority k logprobs].each { |key| body[key]?.should be_nil }
      body["presence_penalty"].as_f.should eq(0.5)
    end
    request.documents << Crig::Completion::Request::Document.new("harbor-1", "Dock Seven.")
    path, body = ::CohereNative.sent(request, Cohere::ChatRoute::Auto)
    path.should eq("/v2/chat")
    body["k"].as_i.should eq(40)
    body["citation_options"]["mode"].as_s.should eq("ACCURATE")
  end
end
