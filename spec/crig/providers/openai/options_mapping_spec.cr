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
