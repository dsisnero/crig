require "../../../spec_helper"

# Ported from `providers/openai/options/tests.rs` (v0.44.0, #2616): each
# OpenAI-compatible dialect's Chat Completions option table, read through the
# wire it belongs to. Cohere's and Ollama's own wires answer first and are
# pinned by their provider specs; every other dialect answers here.
private alias DopOptions = Crig::Providers::OpenAI::Options
private alias DopMap = Crig::Completion::Options::OptionMap
private alias DopMapping = Crig::Completion::Options::Mapping
private alias DopReasoning = Crig::Completion::Options::Reasoning
private alias DopEffort = Crig::Completion::Options::Effort
private alias DopCache = Crig::Completion::Options::CacheRetention
private alias DopTier = Crig::Completion::Options::ServiceTier
private alias DopVerbosity = Crig::Completion::Options::Verbosity
private alias DopFields = Crig::Completion::Options::OptionFields
private alias DopGeneration = Crig::Completion::Options::GenerationOptions
private alias DopDialects = Crig::Providers::OpenAI::Wire::Dialects

private def dop_sent(mapping : DopMapping) : JSON::Any
  mapping.value || raise "the mapping sends nothing (#{mapping.kind})"
end

private def dop_reasoning(kind : String) : DopReasoning
  return DopReasoning.off if kind == "off"

  effort = case kind
           when "minimal" then DopEffort::Minimal
           when "low"     then DopEffort::Low
           when "medium"  then DopEffort::Medium
           when "high"    then DopEffort::High
           when "xhigh"   then DopEffort::XHigh
           when "max"     then DopEffort::Max
           else                DopEffort::Medium
           end
  DopReasoning.effort(effort)
end

private def dop_fields(**args) : DopFields
  DopFields.new(**args)
end

# The body a dialect's wire sends for `generation`, prepared as a run prepares
# it (the mapped options fold into the request's layers).
private def dop_body(dialect, model : String, generation : DopGeneration) : Hash(String, JSON::Any)
  wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "test-key").chat(model)
  dop_encoded_body(wire, generation)
end

private def dop_encoded_body(wire, generation : DopGeneration) : Hash(String, JSON::Any)
  request = Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")], options: generation)
  prepared = Crig::Operation::Completion.new.prepare(request, wire)
  encoded = wire.encode(prepared, Crig::Wire::Mode::Unary)
  bytes = encoded.body.bytes || raise "a completion wire's request carries no body"
  JSON.parse(String.new(bytes)).as_h
end

describe "the provider dialects' option tables" do
  it "maps llama.cpp's effort, cache and stop answers" do
    map = DopOptions.llamacpp_options(DopFields.new(
      reasoning: DopReasoning.effort(DopEffort::High),
      cache: DopCache::None,
      top_p: 0.5,
    ))
    dop_sent(map.reasoning).should eq(JSON.parse(%({"reasoning_effort":"high"})))
    dop_sent(map.cache).should eq(JSON.parse(%({"cache_prompt":false})))
    dop_sent(map.top_p).should eq(JSON.parse(%({"top_p":0.5})))
    DopOptions.llamacpp_options(DopFields.new(cache: DopCache::Short)).cache.kind.omit?.should be_true
    DopOptions.llamacpp_options(DopFields.new(reasoning: DopReasoning.budget(1024)))
      .reasoning.reason.to_s.should contain("per server")
  end

  it "maps DeepSeek's thinking switch and its three levels" do
    off = DopOptions.deepseek_options(DopFields.new(reasoning: DopReasoning.off))
    dop_sent(off.reasoning).should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))

    high = DopOptions.deepseek_options(DopFields.new(reasoning: DopReasoning.effort(DopEffort::High)))
    dop_sent(high.reasoning).should eq(
      JSON.parse(%({"thinking":{"type":"enabled"},"reasoning_effort":"high"}))
    )
    DopOptions.deepseek_options(DopFields.new(reasoning: DopReasoning.effort(DopEffort::Medium)))
      .reasoning.reason.to_s.should contain("`low`, `high` and `max`")
    DopOptions.deepseek_options(DopFields.new(stop: (1..17).map(&.to_s))).stop.reason.to_s
      .should contain("at most 16")
  end

  it "maps MiMo's thinking switch, top_p rule and stop limit" do
    off = DopOptions.xiaomimimo_options(DopFields.new(reasoning: DopReasoning.off, top_p: 0.5))
    dop_sent(off.reasoning).should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))
    dop_sent(off.top_p).should eq(JSON.parse(%({"top_p":0.5})))

    thinking = DopOptions.xiaomimimo_options(DopFields.new(top_p: 0.5))
    thinking.top_p.reason.to_s.should contain("fixes `top_p` at 0.95")
    DopOptions.xiaomimimo_options(DopFields.new(stop: %w[a b c d e])).stop.reason.to_s
      .should contain("at most 4")
  end

  it "refuses every option on Mira" do
    map = DopOptions.refuse_all(DopFields.new(reasoning: DopReasoning.off), "Mira rejects every pass-through parameter")
    map.reasoning.reason.to_s.should contain("Mira rejects")
    map.cache.kind.nothing?.should be_true
  end

  it "maps OpenRouter's reasoning, cache marker and tiers" do
    # An automatic upstream takes no marker, and its `auto` tier sends nothing.
    automatic = DopOptions.openrouter_options("openai/gpt-5.2", DopFields.new(
      reasoning: DopReasoning.off, cache: DopCache::Short, service_tier: DopTier::Auto,
    ))
    dop_sent(automatic.reasoning).should eq(JSON.parse(%({"reasoning":{"effort":"none"}})))
    automatic.cache.kind.omit?.should be_true
    automatic.service_tier.kind.omit?.should be_true

    # An Anthropic upstream takes a budget and an hour-long marker.
    budget = DopOptions.openrouter_options("anthropic/claude-sonnet-4.5", DopFields.new(
      reasoning: DopReasoning.budget(2048), cache: DopCache::Long,
    ))
    dop_sent(budget.reasoning).should eq(JSON.parse(%({"reasoning":{"max_tokens":2048}})))
    dop_sent(budget.cache).should eq(JSON.parse(%({"cache_control":{"type":"ephemeral","ttl":"1h"}})))

    # An OpenAI upstream takes an effort level, not a budget.
    DopOptions.openrouter_options("openai/gpt-5.2", DopFields.new(reasoning: DopReasoning.budget(2048)))
      .reasoning.reason.to_s.should contain("not a budget")

    tiers = DopOptions.openrouter_options("anthropic/claude-sonnet-4.5", DopFields.new(
      service_tier: DopTier::Priority, verbosity: DopVerbosity::High, seed: 7_u64, stop: %w[a b c d e],
    ))
    dop_sent(tiers.service_tier).should eq(JSON.parse(%({"service_tier":"priority"})))
    dop_sent(tiers.verbosity).should eq(JSON.parse(%({"verbosity":"high"})))
    dop_sent(tiers.seed).should eq(JSON.parse(%({"seed":7})))
    tiers.stop.reason.to_s.should contain("at most 4")
  end

  it "refuses OpenRouter's off only where the upstream row cannot turn reasoning off" do
    off = DopFields.new(reasoning: DopReasoning.off)
    DopOptions.openrouter_options("openai/gpt-5-nano", off).reasoning.reason.to_s
      .should contain("cannot turn reasoning off")
    # A row that lists no option, and an unlisted id, are sent.
    ["anthropic/claude-haiku-4.5", "aion-labs/aion-2.0", "vendor/unlisted-model"].each do |model|
      dop_sent(DopOptions.openrouter_options(model, off).reasoning)
        .should eq(JSON.parse(%({"reasoning":{"effort":"none"}})))
    end
  end

  it "gives OpenRouter's Responses contract the options door its upstream takes" do
    explicit = DopOptions.openrouter_responses_options("openai/gpt-5.6", DopFields.new(cache: DopCache::None))
    dop_sent(explicit.cache).should eq(JSON.parse(%({"prompt_cache_options":{"mode":"explicit"}})))
    # Every other upstream keeps the Chat answers.
    DopOptions.openrouter_responses_options("anthropic/claude-sonnet-4.5", DopFields.new(cache: DopCache::None))
      .cache.kind.omit?.should be_true
    responses = DopOptions.openrouter_responses_options("openai/gpt-5.2", DopFields.new(
      reasoning: DopReasoning.effort(DopEffort::High), verbosity: DopVerbosity::Low,
      parallel_tool_calls: false, top_p: 0.5, seed: 7_u64, stop: ["END"],
    ))
    dop_sent(responses.reasoning).should eq(JSON.parse(%({"reasoning":{"effort":"high"}})))
    dop_sent(responses.verbosity).should eq(JSON.parse(%({"text":{"verbosity":"low"}})))
    dop_sent(responses.parallel_tool_calls).should eq(JSON.parse(%({"parallel_tool_calls":false})))
    dop_sent(responses.top_p).should eq(JSON.parse(%({"top_p":0.5})))
    responses.seed.reason.to_s.should contain("no seed")
    responses.stop.reason.to_s.should contain("no stop")
  end

  it "maps Mistral's catalog effort, random_seed and two tiers" do
    high = DopOptions.mistral_options("mistral-small-latest", DopFields.new(
      reasoning: DopReasoning.effort(DopEffort::High), seed: 3_u64,
    ))
    dop_sent(high.reasoning).should eq(JSON.parse(%({"reasoning_effort":"high"})))
    # Its seed field is `random_seed`, and no `seed` is sent beside it.
    dop_sent(high.seed).should eq(JSON.parse(%({"random_seed":3})))

    DopOptions.mistral_options("mistral-small-latest", DopFields.new(reasoning: DopReasoning.effort(DopEffort::Low)))
      .reasoning.reason.to_s.should contain("no `low` effort level")

    tiers = ->(tier : DopTier) { DopOptions.mistral_options("mistral-large", DopFields.new(service_tier: tier)).service_tier }
    dop_sent(tiers.call(DopTier::Auto)).should eq(JSON.parse(%({"service_tier":"auto"})))
    dop_sent(tiers.call(DopTier::Default)).should eq(JSON.parse(%({"service_tier":"standard_only"})))
    tiers.call(DopTier::Flex).reason.to_s.should contain("`auto` and standard tiers only")

    cache = DopOptions.mistral_options("mistral-large", DopFields.new(cache: DopCache::Short))
    cache.cache.kind.omit?.should be_true
    DopOptions.mistral_options("mistral-large", DopFields.new(stop: (1..9).map(&.to_s))).stop.kind.send?
      .should be_true
  end

  it "maps Groq's catalog effort, four tiers and the GPT-OSS rule" do
    tiers = ->(tier : DopTier) { DopOptions.groq_options("qwen/qwen3.8-27b", DopFields.new(service_tier: tier)).service_tier }
    dop_sent(tiers.call(DopTier::Auto)).should eq(JSON.parse(%({"service_tier":"auto"})))
    dop_sent(tiers.call(DopTier::Default)).should eq(JSON.parse(%({"service_tier":"on_demand"})))
    dop_sent(tiers.call(DopTier::Flex)).should eq(JSON.parse(%({"service_tier":"flex"})))
    dop_sent(tiers.call(DopTier::Priority)).should eq(JSON.parse(%({"service_tier":"performance"})))

    # A catalogued GPT-OSS id keeps its row, which cannot turn reasoning off.
    DopOptions.groq_options("openai/gpt-oss-120b", DopFields.new(reasoning: DopReasoning.off))
      .reasoning.reason.to_s.should contain("cannot be turned off")
    # An id the catalog does not list keeps the name rule.
    DopOptions.groq_options("openai/gpt-oss-unlisted", DopFields.new(reasoning: DopReasoning.off))
      .reasoning.reason.to_s.should contain("GPT-OSS cannot turn reasoning off")
    # A row that lists `none` among its levels turns reasoning off.
    dop_sent(DopOptions.groq_options("qwen/qwen3.8-27b", DopFields.new(reasoning: DopReasoning.off)).reasoning)
      .should eq(JSON.parse(%({"reasoning_effort":"none"})))
    DopOptions.groq_options("qwen/qwen3.8-27b", DopFields.new(stop: %w[a b c d e])).stop.reason.to_s
      .should contain("at most 4")
  end

  it "maps Together's reasoning switch and refusals" do
    off = DopOptions.together_options(DopFields.new(reasoning: DopReasoning.off))
    dop_sent(off.reasoning).should eq(JSON.parse(%({"reasoning":{"enabled":false}})))

    medium = DopOptions.together_options(DopFields.new(reasoning: DopReasoning.effort(DopEffort::Medium)))
    dop_sent(medium.reasoning).should eq(
      JSON.parse(%({"reasoning":{"enabled":true},"reasoning_effort":"medium"}))
    )
    DopOptions.together_options(DopFields.new(reasoning: DopReasoning.effort(DopEffort::Minimal)))
      .reasoning.reason.to_s.should contain("no `minimal` effort level")
    DopOptions.together_options(DopFields.new(reasoning: DopReasoning.budget(1024)))
      .reasoning.reason.to_s.should contain("not a budget")

    refusals = DopOptions.together_options(DopFields.new(
      service_tier: DopTier::Default, verbosity: DopVerbosity::Low, parallel_tool_calls: true,
    ))
    refusals.service_tier.reason.to_s.should contain("no service tiers")
    refusals.verbosity.reason.to_s.should contain("no verbosity")
    refusals.parallel_tool_calls.reason.to_s.should contain("unverified for together")
    dop_sent(DopOptions.together_options(DopFields.new(seed: 7_u64)).seed)
      .should eq(JSON.parse(%({"seed":7})))
  end

  it "maps Venice's cache retention and catalog effort" do
    long = DopOptions.venice_options("venice-uncensored", DopFields.new(cache: DopCache::Long))
    dop_sent(long.cache).should eq(JSON.parse(%({"prompt_cache_retention":"24h"})))
    dop_sent(DopOptions.venice_options("venice-uncensored", DopFields.new(cache: DopCache::Short)).cache)
      .should eq(JSON.parse(%({"prompt_cache_retention":"default"})))
    DopOptions.venice_options("venice-uncensored", DopFields.new(cache: DopCache::None))
      .cache.reason.to_s.should contain("cannot be turned off")

    DopOptions.venice_options("qwen3-5-9b", DopFields.new(reasoning: DopReasoning.effort(DopEffort::XHigh)))
      .reasoning.reason.to_s.should contain("no `xhigh` effort level")
    # A row that lists no reasoning option is sent either way.
    DopOptions.venice_options("claude-opus-4-5", DopFields.new(reasoning: DopReasoning.off))
      .reasoning.kind.send?.should be_true
    dop_sent(DopOptions.venice_options("claude-opus-4-5", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High))).reasoning)
      .should eq(JSON.parse(%({"reasoning_effort":"high"})))
    DopOptions.venice_options("venice-uncensored", DopFields.new(stop: %w[a b c d e])).stop.reason.to_s
      .should contain("at most 4")
  end

  it "maps Moonshot's thinking switch, cache TTLs and stop limits" do
    k26 = DopOptions.moonshot_options("kimi-k2.6", DopFields.new(
      reasoning: DopReasoning.off, cache: DopCache::Short,
    ))
    dop_sent(k26.reasoning).should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))
    dop_sent(k26.cache).should eq(JSON.parse(%({"prompt_cache_options":{"mode":"implicit","ttl":"5m"}})))
    dop_sent(DopOptions.moonshot_options("kimi-k2.6", DopFields.new(cache: DopCache::Long)).cache)
      .should eq(JSON.parse(%({"prompt_cache_options":{"mode":"implicit","ttl":"1h"}})))
    DopOptions.moonshot_options("kimi-k2.6", DopFields.new(cache: DopCache::None)).cache.reason.to_s
      .should contain("cannot be turned off")

    # Kimi K3 takes `low`, `high` and `max`.
    dop_sent(DopOptions.moonshot_options("kimi-k3", DopFields.new(reasoning: DopReasoning.effort(DopEffort::Max))).reasoning)
      .should eq(JSON.parse(%({"reasoning_effort":"max"})))
    DopOptions.moonshot_options("kimi-k3", DopFields.new(reasoning: DopReasoning.off))
      .reasoning.reason.to_s.should contain("cannot turn thinking off")
    DopOptions.moonshot_options("kimi-k2.6", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High)))
      .reasoning.reason.to_s.should contain("no such effort level")

    unverified = DopOptions.moonshot_options("kimi-k3", DopFields.new(
      service_tier: DopTier::Default, verbosity: DopVerbosity::Low,
      parallel_tool_calls: true, top_p: 0.5, seed: 7_u64,
    ))
    unverified.service_tier.reason.to_s.should contain("unverified for moonshot")
    unverified.top_p.reason.to_s.should contain("unverified for moonshot")
    DopOptions.moonshot_options("kimi-k3", DopFields.new(stop: ["x" * 33])).stop.reason.to_s
      .should contain("at most 32 bytes")
    dop_sent(DopOptions.moonshot_options("kimi-k3", DopFields.new(stop: %w[a b c d e])).stop)
      .should eq(JSON.parse(%({"stop":["a","b","c","d","e"]})))
    DopOptions.moonshot_options("kimi-k3", DopFields.new(stop: %w[a b c d e f])).stop.reason.to_s
      .should contain("at most 5")
  end

  it "maps Z.AI's thinking rules, top_p range and stop limit" do
    # GLM 4 switches thinking on and off and takes no level.
    DopOptions.zai_options("glm-4.7", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High)))
      .reasoning.reason.to_s.should contain("no such effort level")
    dop_sent(DopOptions.zai_options("glm-4.7", DopFields.new(reasoning: DopReasoning.off)).reasoning)
      .should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))

    # A later model takes `low`, `high` and `max`.
    dop_sent(DopOptions.zai_options("glm-5", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High))).reasoning)
      .should eq(JSON.parse(%({"thinking":{"type":"enabled"},"reasoning_effort":"high"})))
    DopOptions.zai_options("glm-5", DopFields.new(reasoning: DopReasoning.budget(1024)))
      .reasoning.reason.to_s.should contain("not a budget")

    dop_sent(DopOptions.zai_options("glm-5", DopFields.new(top_p: 0.5)).top_p)
      .should eq(JSON.parse(%({"top_p":0.5})))
    DopOptions.zai_options("glm-5", DopFields.new(top_p: 0.0)).top_p.reason.to_s
      .should contain("0.01 to 1.0")
    DopOptions.zai_options("glm-5", DopFields.new(seed: 7_u64)).seed.reason.to_s
      .should contain("no such parameter")
    DopOptions.zai_options("glm-5", DopFields.new(cache: DopCache::Short)).cache.kind.omit?.should be_true
    DopOptions.zai_options("glm-5", DopFields.new(stop: %w[a b c d e])).stop.reason.to_s
      .should contain("at most 4")
  end

  it "maps Perplexity's deep-research effort and refusals" do
    effort = DopOptions.perplexity_options("sonar-deep-research", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High)))
    dop_sent(effort.reasoning).should eq(JSON.parse(%({"reasoning_effort":"high"})))
    DopOptions.perplexity_options("sonar-deep-research", DopFields.new(reasoning: DopReasoning.effort(DopEffort::XHigh)))
      .reasoning.reason.to_s.should contain("only `sonar-deep-research`")
    DopOptions.perplexity_options("sonar-pro", DopFields.new(reasoning: DopReasoning.effort(DopEffort::Low)))
      .reasoning.reason.to_s.should contain("only `sonar-deep-research`")
    DopOptions.perplexity_options("sonar-pro", DopFields.new(reasoning: DopReasoning.off))
      .reasoning.reason.to_s.should contain("only `sonar-deep-research`")

    dop_sent(DopOptions.perplexity_options("sonar-pro", DopFields.new(top_p: 0.5)).top_p)
      .should eq(JSON.parse(%({"top_p":0.5})))
    refusals = DopOptions.perplexity_options("sonar-pro", DopFields.new(
      cache: DopCache::Short, service_tier: DopTier::Default, verbosity: DopVerbosity::Low, parallel_tool_calls: true,
    ))
    refusals.cache.reason.to_s.should contain("Perplexity does not support it")
    refusals.service_tier.reason.to_s.should contain("Perplexity does not support it")
    DopOptions.perplexity_options("sonar-pro", DopFields.new(seed: 7_u64)).seed.reason.to_s
      .should contain("unverified for perplexity")
  end

  it "maps MiniMax's M3 switch and M3.1 Flash adaptive effort" do
    # M3 switches thinking off; the toggle-only rule needs that exact model.
    dop_sent(DopOptions.minimax_options("MiniMax-M3", DopFields.new(reasoning: DopReasoning.off)).reasoning)
      .should eq(JSON.parse(%({"thinking":{"type":"disabled"}})))
    DopOptions.minimax_options("MiniMax-M2.5", DopFields.new(reasoning: DopReasoning.off))
      .reasoning.reason.to_s.should contain("cannot be disabled")

    # M3.1 Flash takes an adaptive effort level, but never `minimal`.
    flash = DopOptions.minimax_options("minimax-m3.1", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High)))
    dop_sent(flash.reasoning).should eq(
      JSON.parse(%({"thinking":{"type":"adaptive"},"reasoning_effort":"high"}))
    )
    DopOptions.minimax_options("minimax-m3.1", DopFields.new(reasoning: DopReasoning.effort(DopEffort::Minimal)))
      .reasoning.reason.to_s.should contain("no `minimal` effort")
    DopOptions.minimax_options("MiniMax-M3", DopFields.new(reasoning: DopReasoning.effort(DopEffort::High)))
      .reasoning.reason.to_s.should contain("takes no effort level")
    DopOptions.minimax_options("MiniMax-M3", DopFields.new(reasoning: DopReasoning.budget(1024)))
      .reasoning.reason.to_s.should contain("does not support it")

    DopOptions.minimax_options("MiniMax-M3", DopFields.new(cache: DopCache::Short)).cache.kind.omit?.should be_true
    DopOptions.minimax_options("MiniMax-M3", DopFields.new(cache: DopCache::Long)).cache.reason.to_s
      .should contain("does not support it")
    DopOptions.minimax_options("MiniMax-M3", DopFields.new(parallel_tool_calls: true)).parallel_tool_calls.reason.to_s
      .should contain("unverified for minimax")
  end

  it "refuses Mistral, Groq and Venice reasoning exactly where the catalog does" do
    mappers = {
      DopDialects::MISTRAL.name => ->(model : String, fields : DopFields) { DopOptions.mistral_options(model, fields) },
      DopDialects::GROQ.name    => ->(model : String, fields : DopFields) { DopOptions.groq_options(model, fields) },
      DopDialects::VENICE.name  => ->(model : String, fields : DopFields) { DopOptions.venice_options(model, fields) },
    }
    kinds = ["off", "minimal", "low", "medium", "high", "xhigh", "max"]

    mappers.each do |vendor, mapper|
      checked = 0
      Crig::Catalog::Catalog.builtin.each do |spec|
        next unless spec.provider.vendor == vendor

        support = spec.reasoning
        unlisted_options = support.supported? && support.levels.empty? && support.budget.nil? && !support.can_disable?
        kinds.each do |kind|
          reasoning = dop_reasoning(kind)
          refused = mapper.call(spec.id, DopFields.new(reasoning: reasoning)).reasoning.kind.unsupported?
          expected = !unlisted_options && !spec.validate(DopGeneration.new.reasoning(reasoning)).nil?
          refused.should eq(expected), "#{vendor}: #{spec.id}: #{kind}"
          checked += 1
        end
      end
      checked.should be > 50, vendor

      # An unlisted id takes every effort level.
      dop_sent(mapper.call("a-model-the-catalog-does-not-list",
        DopFields.new(reasoning: DopReasoning.effort(DopEffort::XHigh))).reasoning)
        .should eq(JSON.parse(%({"reasoning_effort":"xhigh"}))), vendor
    end

    # The three rows the pin names, each refused by its own catalog row.
    DopOptions.mistral_options("mistral-small-latest", DopFields.new(reasoning: DopReasoning.effort(DopEffort::Low)))
      .reasoning.kind.unsupported?.should be_true
    DopOptions.groq_options("openai/gpt-oss-20b", DopFields.new(reasoning: DopReasoning.effort(DopEffort::XHigh)))
      .reasoning.kind.unsupported?.should be_true
    DopOptions.venice_options("qwen3-5-9b", DopFields.new(reasoning: DopReasoning.effort(DopEffort::XHigh)))
      .reasoning.kind.unsupported?.should be_true
  end

  it "reads the per-request model override for its answers" do
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(DopDialects::MISTRAL, "test-key")
      .chat("mistral-large")
    low = DopGeneration.new.reasoning(DopReasoning.effort(DopEffort::Low))

    # The handle's model is not catalogued, so it takes every effort level.
    body = dop_encoded_body(wire, low)
    body["reasoning_effort"]?.should eq(JSON.parse(%("low")))

    # A request that names a catalogued model is judged by that model's row.
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")], model: "mistral-small-latest", options: low)
    error = expect_raises(Crig::EncodeError) do
      prepared = Crig::Operation::Completion.new.prepare(request, wire)
      wire.encode(prepared, Crig::Wire::Mode::Unary)
    end
    error.into_provider_error.unsupported_option.not_nil!.option.should eq("reasoning")
  end

  it "refuses every option on a gateway rig does not know" do
    gateway = Crig::Providers::OpenAI::Wire::Dialect.gateway(
      "mygw", "https://gateway.example/v1", "MYGW_KEY")
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(gateway, "test-key").chat("model")

    error = expect_raises(Crig::EncodeError, "`top_p` is not supported by") do
      dop_encoded_body(wire, DopGeneration.new.top_p(0.5))
    end
    error.into_provider_error.unsupported_option.not_nil!.option.should eq("top_p")

    # No option set: the body carries no trace of one.
    body = dop_encoded_body(wire, DopGeneration.new)
    body.has_key?("top_p").should be_false
  end

  it "answers OpenRouter's Responses contract from its own wire" do
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(DopDialects::OPENROUTER, "test-key")
      .responses("openai/gpt-5.6")
    body = dop_encoded_body(wire, DopGeneration.new.cache(DopCache::None))
    body["prompt_cache_options"]?.should eq(JSON.parse(%({"mode":"explicit"})))
    # A Chat-only answer is not written by the Responses route.
    body = dop_encoded_body(wire, DopGeneration.new.service_tier(DopTier::Priority))
    body["service_tier"]?.should eq(JSON.parse(%("priority")))
  end

  it "answers each dialect's table from its own wire" do
    # One distinctive answer per dialect, read off the body the wire sends.
    rows = [
      {DopDialects::OPENROUTER, "anthropic/claude-sonnet-4.5",
       DopGeneration.new.reasoning(DopReasoning.budget(2048)), "reasoning", JSON.parse(%({"max_tokens":2048}))},
      {DopDialects::MISTRAL, "mistral-large",
       DopGeneration.new.service_tier(DopTier::Default), "service_tier", JSON.parse(%("standard_only"))},
      {DopDialects::GROQ, "qwen/qwen3.8-27b",
       DopGeneration.new.service_tier(DopTier::Priority), "service_tier", JSON.parse(%("performance"))},
      {DopDialects::TOGETHER, "meta-llama/Llama-3.3-70B",
       DopGeneration.new.reasoning(DopReasoning.off), "reasoning", JSON.parse(%({"enabled":false}))},
      {DopDialects::VENICE, "venice-uncensored",
       DopGeneration.new.cache(DopCache::Long), "prompt_cache_retention", JSON.parse(%("24h"))},
      {DopDialects::MOONSHOT, "kimi-k2.6",
       DopGeneration.new.cache(DopCache::Short), "prompt_cache_options", JSON.parse(%({"mode":"implicit","ttl":"5m"}))},
      {DopDialects::ZAI, "glm-5",
       DopGeneration.new.reasoning(DopReasoning.effort(DopEffort::High)), "reasoning_effort", JSON.parse(%("high"))},
      {DopDialects::PERPLEXITY, "sonar-deep-research",
       DopGeneration.new.reasoning(DopReasoning.effort(DopEffort::High)), "reasoning_effort", JSON.parse(%("high"))},
      {DopDialects::MINIMAX, "minimax-m3.1",
       DopGeneration.new.reasoning(DopReasoning.effort(DopEffort::High)), "thinking", JSON.parse(%({"type":"adaptive"}))},
    ]

    rows.each do |(dialect, model, generation, key, expected)|
      body = dop_body(dialect, model, generation)
      body[key]?.should eq(expected), "#{dialect.name}: #{model}: #{key}: #{body}"
    end
  end
end
