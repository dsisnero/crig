require "../../../spec_helper"

# Ported from `providers/openrouter/extension/tests.rs` (upstream v0.44 #2750):
# OpenRouter's typed options as the bodies they encode to, its fallback list as
# the request's own, and its extras read from recorded Chat and Responses replies.
#
# The streamed-extras parity is Phase 5's; every encoder cell runs against the
# provider's own wire, so the typed section and the mapped generation option meet
# in one body.
private alias OrExtension = Crig::Providers::OpenRouter::Extension
private alias OrOptions = Crig::Providers::OpenRouter::OpenRouterOptions
private alias OrShared = Crig::Providers::OpenRouter::OpenRouterShared
private alias OrPreferences = Crig::Providers::OpenRouter::ProviderPreferences
private alias OrSortConfig = Crig::Providers::OpenRouter::ProviderSortConfig
private alias OrSortStrategy = Crig::Providers::OpenRouter::ProviderSortStrategy
private alias OrPartition = Crig::Providers::OpenRouter::SortPartition
private alias OrDataPolicy = Crig::Providers::OpenRouter::DataCollection
private alias OrQuantization = Crig::Providers::OpenRouter::Quantization
private alias OrThroughput = Crig::Providers::OpenRouter::ThroughputThreshold
private alias OrLatency = Crig::Providers::OpenRouter::LatencyThreshold
private alias OrPercentiles = Crig::Providers::OpenRouter::PercentileThresholds
private alias OrMaxPrice = Crig::Providers::OpenRouter::MaxPrice
private alias OrFallbacks = Crig::Providers::OpenRouter::ModelFallbacks
private alias OrEmptyFallbacks = Crig::Providers::OpenRouter::EmptyFallbacks
private alias OrSummary = Crig::Providers::OpenRouter::ReasoningSummary
private alias OrExtras = Crig::Providers::OpenRouter::OpenRouterExtras

private OR_MODEL = "openai/gpt-4o-mini"

private def or_chat_wire(model : String = OR_MODEL)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "key",
  ).chat(model)
end

private def or_responses_wire(model : String = OR_MODEL)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "key",
  ).responses(model)
end

# What the options contribute to a body: the shared section, merged over an empty
# base. A wire does not read `FinalBody` yet (Phase 5's one-step fold), so this is
# the provider layer alone.
private def or_body(options : OrOptions, wire = or_chat_wire)
  extension_body(wire, options)
end

# The body the wire itself encodes, for the cells that assert the request's own
# fields beside the layer's.
private def or_encoded(
  request : Crig::Completion::Request::CompletionRequest,
  wire = or_chat_wire,
  mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary,
) : JSON::Any
  extension_encoded_body(wire, request, mode)
end

private def or_fallbacks(models : Array(String)) : OrFallbacks
  OrFallbacks.new(models)
end

describe "OpenRouter's request options" do
  it "writes provider preferences under provider" do
    preferences = OrPreferences.new
      .order(["anthropic", "openai"])
      .only(["anthropic"])
      .ignore(["deepinfra"])
      .allow_fallbacks(false)
      .require_parameters(true)
      .data_collection(OrDataPolicy::Deny)
      .zdr(true)
      .sort(
        OrSortConfig.new(OrSortStrategy::Throughput)
          .partition(OrPartition::None),
      )
      .preferred_min_throughput(OrThroughput.percentile(
        OrPercentiles.new.p50(10.0).p75(20.0).p90(30.0).p99(40.0),
      ))
      .preferred_max_latency(OrLatency.simple(2.5))
      .max_price(
        OrMaxPrice.new.prompt(1.0).completion(2.0).request(0.5).image(0.25),
      )
      .quantizations([OrQuantization::Int4, OrQuantization::Fp8])

    or_body(OrOptions.new.provider(preferences))["provider"].should eq(JSON.parse(
      %({"order": ["anthropic", "openai"], "only": ["anthropic"],) +
      %("ignore": ["deepinfra"], "allow_fallbacks": false,) +
      %("require_parameters": true, "data_collection": "deny", "zdr": true,) +
      %("sort": {"by": "throughput", "partition": "none"},) +
      %("preferred_min_throughput": {"p50": 10.0, "p75": 20.0, "p90": 30.0, "p99": 40.0},) +
      %("preferred_max_latency": 2.5,) +
      %("max_price": {"prompt": 1.0, "completion": 2.0, "request": 0.5, "image": 0.25},) +
      %("quantizations": ["int4", "fp8"]}),
    ))
  end

  it "writes a simple sort as its strategy" do
    body = or_body(OrOptions.new.provider(OrPreferences.new.cheapest))
    body["provider"].should eq(JSON.parse(%({"sort": "price"})))
  end

  it "writes fallbacks at the top level" do
    body = or_body(OrOptions.new.models(or_fallbacks(["anthropic/claude-sonnet-4.6"])))
    body["models"].should eq(JSON.parse(%(["anthropic/claude-sonnet-4.6"])))
  end

  it "writes plugins at the top level" do
    body = or_body(OrOptions.new.plugin(JSON.parse(%({"id": "web", "max_results": 3}))))
    body["plugins"].should eq(JSON.parse(%([{"id": "web", "max_results": 3}])))
  end

  it "writes the session id at the top level" do
    or_body(OrOptions.new.session_id("session-1"))["session_id"].not_nil!.as_s.should eq("session-1")
  end

  it "writes metadata under metadata" do
    or_body(OrOptions.new.metadata("tenant", "acme"))["metadata"]
      .should eq(JSON.parse(%({"tenant": "acme"})))
  end

  it "writes the reasoning summary under reasoning" do
    or_body(OrOptions.new.reasoning_summary(OrSummary::Detailed))["reasoning"]
      .should eq(JSON.parse(%({"summary": "detailed"})))
  end

  # `false` is a set option ("do not leave the reasoning out"), so it is written.
  it "writes an excluded reasoning as false rather than leaving it out" do
    or_body(OrOptions.new.reasoning_exclude(false))["reasoning"]
      .should eq(JSON.parse(%({"exclude": false})))
  end

  # upstream `reasoning_exclude_joins_the_mapped_effort`
  it "joins the typed exclude to the mapped effort" do
    request = extension_request(OrOptions.new.reasoning_exclude(true))
      .options(Crig::Completion::Options::GenerationOptions.new.reasoning(
        Crig::Completion::Options::Effort::High,
      ))

    or_encoded(request)["reasoning"].should eq(
      JSON.parse(%({"effort": "high", "exclude": true})),
    )
  end

  it "writes the sampling knobs at the top level" do
    or_body(OrOptions.new.top_k(40))["top_k"].not_nil!.as_i.should eq(40)
    or_body(OrOptions.new.min_p(0.05))["min_p"].not_nil!.as_f.should eq(0.05)
    or_body(OrOptions.new.top_a(0.2))["top_a"].not_nil!.as_f.should eq(0.2)
    or_body(OrOptions.new.repetition_penalty(1.1))["repetition_penalty"].not_nil!.as_f.should eq(1.1)
  end

  it "writes the end user at the top level" do
    or_body(OrOptions.new.user("user-1"))["user"].not_nil!.as_s.should eq("user-1")
  end

  # One entry serves both routes: the shared section reaches the Responses body
  # too.
  it "reaches the Responses route" do
    options = OrOptions.new
      .provider(OrPreferences.new.only(["openai"]))
      .top_k(5)
    body = extension_body(or_responses_wire, options)
    body["provider"].should eq(JSON.parse(%({"only": ["openai"]})))
    body["top_k"].not_nil!.as_i.should eq(5)
  end

  it "writes no leaf the request or a mapped option owns" do
    options = OrOptions.new
      .provider(OrPreferences.new.zdr(true))
      .models(or_fallbacks(["a/b"]))
      .plugin(JSON.parse(%({"id": "web"})))
      .session_id("s")
      .metadata("k", "v")
      .reasoning_exclude(true)
      .reasoning_summary(OrSummary::Auto)
      .top_k(1)
      .min_p(0.1)
      .top_a(0.1)
      .repetition_penalty(1.0)
      .user("u")
    extension_assert_no_reserved_leaf(
      [or_chat_wire, or_chat_wire("anthropic/claude-sonnet-4.6")],
      options,
    )
  end
end

describe "OpenRouter's model fallbacks" do
  it "writes the fallback list beside the request's own model" do
    body = extension_body(
      or_chat_wire("openai/gpt-4o"),
      OrOptions.new.models(or_fallbacks([
        "anthropic/claude-sonnet-4.6",
        "gryphe/mythomax-l2-13b",
      ])),
    )
    body["models"].should eq(JSON.parse(
      %(["anthropic/claude-sonnet-4.6", "gryphe/mythomax-l2-13b"]),
    ))
    # The request's own model is the wire's field, not the layer's.
    or_encoded(extension_request(OrOptions.new), or_chat_wire("openai/gpt-4o"))["model"]
      .not_nil!.as_s.should eq("openai/gpt-4o")
  end

  it "keeps the request's model override as the primary" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
      model: "google/gemini-2.5-flash",
    ).provider_option(OrOptions.new.models(or_fallbacks(["anthropic/claude-sonnet-4.6"])))

    or_encoded(request, or_chat_wire("openai/gpt-4o"))["model"]
      .not_nil!.as_s.should eq("google/gemini-2.5-flash")
    extension_body(or_chat_wire("openai/gpt-4o"), OrOptions.new.models(
      or_fallbacks(["anthropic/claude-sonnet-4.6"]),
    ))["models"].should eq(JSON.parse(%(["anthropic/claude-sonnet-4.6"])))
  end

  it "merges with the provider preferences" do
    body = or_body(OrOptions.new
      .provider(OrPreferences.new.require_parameters(true))
      .models(or_fallbacks(["anthropic/claude-sonnet-4.6"])))
    body["provider"].not_nil!.as_h.not_nil!["require_parameters"].as_bool.should be_true
    body["models"].should eq(JSON.parse(%(["anthropic/claude-sonnet-4.6"])))
  end

  it "rejects an empty list" do
    error = expect_raises(OrEmptyFallbacks) { OrFallbacks.new([] of String) }
    error.message.should eq("model fallbacks need at least one model")
  end

  # Raw `additional_params` rank above typed options, so the raw list wins.
  it "lets raw models beat typed fallbacks" do
    body = extension_body(
      or_chat_wire("openai/gpt-4o"),
      OrOptions.new.models(or_fallbacks(["typed-fallback"])),
      JSON.parse(%({"models": ["from-additional-params"]})),
    )
    body["models"].should eq(JSON.parse(%(["from-additional-params"])))
  end

  it "is omitted when unset" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
    )
    encoded = or_encoded(request)
    encoded["model"].not_nil!.as_s.should eq(OR_MODEL)
    encoded["models"]?.should be_nil
    # No provider entry writes nothing at all.
    extension_body(or_chat_wire, OrOptions.new).empty?.should be_true
  end

  it "survives a streaming encode" do
    request = extension_request(OrOptions.new.models(or_fallbacks(["anthropic/claude-sonnet-4.6"])))
    encoded = or_encoded(request, or_chat_wire("openai/gpt-4o"), Crig::Wire::Mode::Streaming)
    encoded["model"].not_nil!.as_s.should eq("openai/gpt-4o")
    encoded["stream"].not_nil!.as_bool.should be_true
    extension_body(or_chat_wire("openai/gpt-4o"), OrOptions.new.models(
      or_fallbacks(["anthropic/claude-sonnet-4.6"]),
    ))["models"].should_not be_nil
  end
end

describe "OpenRouter's reply extras" do
  it "reads the Chat extras from a recorded reply" do
    raw = JSON.parse(
      extension_recorded_reply("openrouter/raw_capture_matrix/raw_round_trips_openrouter_type"),
    )
    extras = OrExtras.from_reply("openai.chat", raw)

    extras.provider.should eq("Azure")
    extras.cost.should eq(2.7e-6)
    extras.native_finish_reason.should eq("stop")
    extras.system_fingerprint.should eq("fp_369e662417")
    # The recording states `"service_tier": null`, which reads as absent.
    extras.service_tier.should be_nil
    extras.is_byok.should be_false
    extras.cost_details.not_nil!["upstream_inference_cost"].as_f.should eq(2.7e-6)
    extras.prompt_tokens_details.not_nil!.as_h.not_nil!["cached_tokens"].as_i.should eq(0)
    extras.annotations.should be_nil
    # The Chat-only fields are absent on the other route, and vice versa.
    extras.server_tool_use_details.should be_nil
    extras.openrouter_metadata.should be_nil
  end

  it "reads the Responses extras from a recorded reply" do
    raw = JSON.parse(
      extension_recorded_reply(
        "openrouter/openai_responses_compat/openai_responses_raw_response_accepts_service_tier_metadata",
      ),
    )
    extras = OrExtras.from_reply("openai.responses", raw)

    extras.cost.should eq(2.85e-5)
    extras.service_tier.should eq("default")
    extras.is_byok.should be_false
    extras.provider.should be_nil
    extras.native_finish_reason.should be_nil
    # The Responses route spells the prompt-token details `input_tokens_details`.
    extras.prompt_tokens_details.not_nil!.as_h.not_nil!["cache_write_tokens"].as_i.should eq(0)
  end

  # The marker's three names are what makes the extension findable: the key the
  # request stores under, the options that answer for it, and the view a reply is
  # read through. The entry is the shared section, so both routes read it.
  it "names its provider, its options and its extras alike" do
    OrExtension::PROVIDER.should eq("openrouter")
    Crig::Providers::Registry::ProviderId.catalog(OrExtension::PROVIDER).should_not be_nil
    OrExtension::Options.new.provider.should eq(OrExtension::PROVIDER)
    # The only section is the shared one, which every route of the provider reads.
    OrOptions.new.top_k(1).sections.keys.should eq([Crig::Completion::Options::ProviderOptions::SHARED])

    empty = OrExtension::Extras.from_reply("openai.chat", JSON.parse("{}"))
    empty.provider.should be_nil
    empty.cost.should be_nil
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so the
# extras of the recorded stream equal those of the recorded unary answer of the
# same turn — the upstream provider, the cost and the native finish reason.
describe "OpenRouter's extras on both transports" do
  it "reads the same extras from a recorded stream and its unary answer" do
    streamed = extension_streamed_reply(
      or_chat_wire,
      extension_recorded_stream("openrouter/raw_stream_capture_matrix/stream_raw_exposes_terminal_cost_and_provider"),
    ).extras(OrExtension::PROVIDER, OrExtras).not_nil!
    unary = extension_reply(
      or_chat_wire,
      extension_recorded_reply("openrouter/raw_capture_matrix/raw_round_trips_openrouter_type"),
    ).extras(OrExtension::PROVIDER, OrExtras).not_nil!

    streamed.should eq(unary)
    streamed.provider.should eq("Azure")
    streamed.cost.should eq(2.7e-6)
    streamed.native_finish_reason.should eq("stop")
  end
end
