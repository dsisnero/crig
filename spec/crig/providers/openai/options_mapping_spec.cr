require "../../../spec_helper"

# Ported from `providers/openai/options/tests.rs` (v0.44.0, #2616): the OpenAI
# dialect's answers for a request's generation options, read off the catalog's
# own data. The mapping itself is exercised end to end by
# `spec/crig/completion/option_matrix_spec.cr`; these cells pin the catalog rules
# the bodies cannot show.
private alias OmOptions = Crig::Providers::OpenAI::Options
private alias OmMapping = Crig::Completion::Options::Mapping
private alias OmReasoning = Crig::Completion::Options::Reasoning
private alias OmEffort = Crig::Completion::Options::Effort
private alias OmCache = Crig::Completion::Options::CacheRetention
private alias OmVerbosity = Crig::Completion::Options::Verbosity
private alias OmFields = Crig::Completion::Options::OptionFields

private def om_verbosity(name : String, verbosity : OmVerbosity) : OmMapping
  OmOptions.verbosity(name, verbosity, ->(value : OmVerbosity) { OmMapping.send(JSON.parse({verbosity: value.to_wire}.to_json)) })
end

private def om_sent(mapping : OmMapping) : JSON::Any
  mapping.value || raise "the mapping sends nothing (#{mapping.kind})"
end

describe "OpenAI's option mapping" do
  it "reads a model's facts from the catalog" do
    OmOptions.reasons("gpt-5.5").should be_true
    OmOptions.reasons("gpt-4o").should be_false
    # A model the catalog does not list is read by its id.
    OmOptions.reasons("gpt-6-sol-preview").should be_true
    OmOptions.reasons("o3-mini-preview").should be_true
    OmOptions.reasons("gpt-4-turbo-preview").should be_false
    # An id that names neither is unknown (`nil`), not "does not reason".
    OmOptions.reasons("ft:gpt-4o:acme:1").should be_nil

    # The levels it takes are the catalog's: `max` only where listed.
    OmOptions.effort_refusal("gpt-5.5", OmEffort::Max).should_not be_nil
    OmOptions.effort_refusal("gpt-5.5", OmEffort::High).should be_nil
    OmOptions.effort_refusal("unlisted-model", OmEffort::Max).should be_nil
  end

  it "samples by the catalog's sampling rule" do
    # GPT-5.5 is rejected outright, and a reasoning model samples only at
    # effort `none`.
    OmOptions.top_p("gpt-5.5", 0.5, nil).reason.to_s.should contain("GPT-5.5 rejects")
    OmOptions.top_p("gpt-6-luna", 0.5, nil).reason.to_s.should contain("`top_p` only at effort `none`")
    OmOptions.top_p("gpt-6-luna", 0.5, OmReasoning.off).kind.send?.should be_true
    # A model that does not reason takes it.
    OmOptions.top_p("gpt-4o", 0.5, nil).kind.send?.should be_true
  end

  it "samples an unlisted reasoning model only at effort none" do
    # `gpt-5.9-preview` is not listed: its id says it reasons, and it can turn
    # reasoning off.
    OmOptions.top_p("gpt-5.9-preview", 0.5, nil).reason.to_s.should contain("only at effort `none`")
    OmOptions.top_p("gpt-5.9-preview", 0.5, OmReasoning.off).kind.send?.should be_true
    # The o-series cannot turn reasoning off.
    OmOptions.top_p("o3-mini-preview", 0.5, OmReasoning.off).reason.to_s.should contain("no sampling parameters")
  end

  it "refuses stop on a reasoning model, and past four sequences otherwise" do
    OmOptions.stop("gpt-5.5", ["END"]).reason.to_s.should contain("takes no `stop`")
    om_sent(OmOptions.stop("gpt-4o", ["END"])).should eq(JSON.parse(%({"stop":["END"]})))
    OmOptions.stop("gpt-4o", %w[a b c d e]).reason.to_s.should contain("at most 4")
  end

  it "takes only medium verbosity where the model does not reason" do
    om_verbosity("gpt-4o", OmVerbosity::Medium).kind.omit?.should be_true
    om_verbosity("gpt-4o", OmVerbosity::Low).reason.to_s.should contain("only `medium`")
    om_sent(om_verbosity("gpt-5.5", OmVerbosity::Low)).should eq(JSON.parse(%({"verbosity":"low"})))
  end

  it "reads the cache by the catalog's retentions and GPT-5.6's options door" do
    long = OmMapping.send(JSON.parse(%({"prompt_cache_options":{"ttl":"30m"}})))
    # GPT-5.6 and later keep one retention, so `none` is explicit mode and
    # `short` sends nothing.
    om_sent(OmOptions.cache("gpt-6-sol", OmCache::None, long)).should eq(
      JSON.parse(%({"prompt_cache_options":{"mode":"explicit"}}))
    )
    OmOptions.cache("gpt-6-sol", OmCache::Short, long).kind.omit?.should be_true
    OmOptions.cache("gpt-6-sol", OmCache::Long, long).should eq(long)
    # GPT-5.5 lists one 24 hour retention: `short` is refused, `long` is `24h`.
    OmOptions.cache("gpt-5.5", OmCache::Short, long).reason.to_s.should contain("24 hours only")
    om_sent(OmOptions.cache("gpt-5.5", OmCache::Long, long)).should eq(
      JSON.parse(%({"prompt_cache_retention":"24h"}))
    )
    # A model that takes no options before GPT-5.6.
    OmOptions.cache("gpt-4o", OmCache::None, long).reason.to_s.should contain("always on")
  end

  it "refuses turning reasoning off where the catalog says it cannot" do
    OmOptions.off_refusal("gpt-5.5").should be_nil
    # The o-series, a `-pro` model and GPT-5 itself take no effort `none`.
    OmOptions.off_refusal("gpt-5").should_not be_nil
    OmOptions.off_refusal("o3").should_not be_nil
    OmOptions.off_refusal("gpt-5.5-pro").should_not be_nil
    # A model that does not reason is answered before this door is asked.
    OmOptions.off_refusal("gpt-4o").should_not be_nil
  end
end

describe "the OpenAI family's remaining contracts" do
  it "refuses on Azure what its default api-version predates" do
    dated = OmOptions.chat_options(
      "gpt-5.5",
      OmFields.new(verbosity: OmVerbosity::Low),
      Crig::Providers::OpenAI::Wire::Dialects::AZURE_DEFAULT_API_VERSION,
    )
    dated.verbosity.reason.to_s.should contain("unverified on Azure `api-version`")

    # A later version maps it, and Azure takes no `max` effort on Chat.
    later = OmOptions.chat_options(
      "gpt-5.5",
      OmFields.new(reasoning: OmReasoning.effort(OmEffort::Max)),
      "2025-11-01",
    )
    later.reasoning.reason.to_s.should contain("only on Responses")
  end

  it "maps the ChatGPT backend's options" do
    fields = OmFields.new(
      reasoning: OmReasoning.off,
      cache: OmCache::Long,
      service_tier: Crig::Completion::Options::ServiceTier::Flex,
      verbosity: OmVerbosity::High,
      parallel_tool_calls: true,
      top_p: 0.5,
      seed: 7_u64,
      stop: ["END"],
    )
    map = OmOptions.codex_options(fields)
    om_sent(map.reasoning).should eq(JSON.parse(%({"reasoning":{"effort":"none"}})))
    map.cache.kind.omit?.should be_true
    om_sent(map.service_tier).should eq(JSON.parse(%({"service_tier":"flex"})))
    om_sent(map.verbosity).should eq(JSON.parse(%({"text":{"verbosity":"high"}})))
    map.top_p.reason.to_s.should contain("does not take it")
    map.seed.reason.to_s.should contain("does not take it")
    map.stop.reason.to_s.should contain("does not take it")
  end

  it "maps Copilot's codex options" do
    fields = OmFields.new(
      reasoning: OmReasoning.effort(OmEffort::Minimal),
      cache: OmCache::Long,
      top_p: 0.5,
      seed: 7_u64,
      stop: ["END"],
    )
    map = OmOptions.copilot_responses_options(fields)
    map.reasoning.reason.to_s.should contain("no `minimal` effort")
    map.cache.kind.omit?.should be_true
    om_sent(map.top_p).should eq(JSON.parse(%({"top_p":0.5})))
    map.seed.reason.to_s.should contain("no seed")
    map.stop.reason.to_s.should contain("no stop")
  end
end

describe "xAI's option mapping" do
  it "sends xhigh effort on both routes" do
    fields = OmFields.new(reasoning: OmReasoning.effort(OmEffort::XHigh))
    chat = OmOptions.xai_options("grok-4.3", fields)
    om_sent(chat.reasoning).should eq(JSON.parse(%({"reasoning_effort":"xhigh"})))
    responses = OmOptions.xai_responses_options("grok-4.3", fields)
    om_sent(responses.reasoning).should eq(JSON.parse(%({"reasoning":{"effort":"xhigh"}})))
  end

  it "refuses the levels its catalog does not list" do
    minimal = OmOptions.xai_options("grok-4.3", OmFields.new(reasoning: OmReasoning.effort(OmEffort::Minimal)))
    minimal.reasoning.reason.to_s.should contain("no `minimal` effort level")
    budget = OmOptions.xai_options("grok-4.3", OmFields.new(reasoning: OmReasoning.budget(2048)))
    budget.reasoning.reason.to_s.should contain("not a budget")

    # `none` where the model can turn reasoning off; a reasoning Grok model that
    # cannot refuses it, and one that does not reason omits it.
    om_sent(OmOptions.xai_options("grok-4.3", OmFields.new(reasoning: OmReasoning.off)).reasoning)
      .should eq(JSON.parse(%({"reasoning_effort":"none"})))
    OmOptions.xai_options("grok-4-0709", OmFields.new(reasoning: OmReasoning.off))
      .reasoning.reason.to_s.should contain("cannot turn reasoning off")
    OmOptions.xai_options("grok-3-non-reasoning", OmFields.new(reasoning: OmReasoning.off))
      .reasoning.kind.omit?.should be_true
  end

  it "takes the default and priority tiers, automatic caching, and nothing else" do
    tier = ->(value : Crig::Completion::Options::ServiceTier) do
      OmOptions.xai_options("grok-4.3", OmFields.new(service_tier: value)).service_tier
    end
    om_sent(tier.call(Crig::Completion::Options::ServiceTier::Default))
      .should eq(JSON.parse(%({"service_tier":"default"})))
    om_sent(tier.call(Crig::Completion::Options::ServiceTier::Priority))
      .should eq(JSON.parse(%({"service_tier":"priority"})))
    tier.call(Crig::Completion::Options::ServiceTier::Flex).reason.to_s.should contain("default and priority")

    cache = ->(value : OmCache) { OmOptions.xai_options("grok-4.3", OmFields.new(cache: value)).cache }
    cache.call(OmCache::Short).kind.omit?.should be_true
    cache.call(OmCache::None).reason.to_s.should contain("cannot be turned off")
    cache.call(OmCache::Long).reason.to_s.should contain("no longer retention")

    map = OmOptions.xai_options("grok-4.3", OmFields.new(
      verbosity: OmVerbosity::Low, seed: 7_u64, stop: ["END"],
    ))
    map.verbosity.reason.to_s.should contain("no verbosity")
    map.seed.reason.to_s.should contain("unverified for xai")
    map.stop.reason.to_s.should contain("no stop sequences")
    # A model that does not reason takes stop sequences.
    om_sent(OmOptions.xai_options("grok-3-non-reasoning", OmFields.new(stop: ["END"])).stop)
      .should eq(JSON.parse(%({"stop":["END"]})))
  end
end

describe "the provider dialects' option tables" do
  it "maps llama.cpp's effort, cache and stop answers" do
    map = OmOptions.llamacpp_options(OmFields.new(
      reasoning: OmReasoning.effort(OmEffort::High),
      cache: OmCache::None,
      top_p: 0.5,
    ))
    om_sent(map.reasoning).should eq(JSON.parse(%({"reasoning_effort":"high"})))
    om_sent(map.cache).should eq(JSON.parse(%({"cache_prompt":false})))
    om_sent(map.top_p).should eq(JSON.parse(%({"top_p":0.5})))
    OmOptions.llamacpp_options(OmFields.new(cache: OmCache::Short)).cache.kind.omit?.should be_true
    OmOptions.llamacpp_options(OmFields.new(reasoning: OmReasoning.budget(1024)))
      .reasoning.reason.to_s.should contain("per server")
  end

  it "maps DeepSeek's thinking switch and its three levels" do
    off = OmOptions.deepseek_options(OmFields.new(reasoning: OmReasoning.off))
    om_sent(off.reasoning).should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))

    high = OmOptions.deepseek_options(OmFields.new(reasoning: OmReasoning.effort(OmEffort::High)))
    om_sent(high.reasoning).should eq(
      JSON.parse(%({"thinking":{"type":"enabled"},"reasoning_effort":"high"}))
    )
    OmOptions.deepseek_options(OmFields.new(reasoning: OmReasoning.effort(OmEffort::Medium)))
      .reasoning.reason.to_s.should contain("`low`, `high` and `max`")
    OmOptions.deepseek_options(OmFields.new(stop: (1..17).map(&.to_s))).stop.reason.to_s
      .should contain("at most 16")
  end

  it "maps MiMo's thinking switch, top_p rule and stop limit" do
    off = OmOptions.xiaomimimo_options(OmFields.new(reasoning: OmReasoning.off, top_p: 0.5))
    om_sent(off.reasoning).should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))
    om_sent(off.top_p).should eq(JSON.parse(%({"top_p":0.5})))

    thinking = OmOptions.xiaomimimo_options(OmFields.new(top_p: 0.5))
    thinking.top_p.reason.to_s.should contain("fixes `top_p` at 0.95")
    OmOptions.xiaomimimo_options(OmFields.new(stop: %w[a b c d e])).stop.reason.to_s
      .should contain("at most 4")
  end

  it "refuses every option on Mira" do
    map = OmOptions.refuse_all(OmFields.new(reasoning: OmReasoning.off), "Mira rejects every pass-through parameter")
    map.reasoning.reason.to_s.should contain("Mira rejects")
    map.cache.kind.nothing?.should be_true
  end
end
