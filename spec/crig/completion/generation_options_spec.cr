require "../../spec_helper"

# The portable generation options (ported from `completion/options/tests.rs`,
# upstream v0.44 #2750): provider-neutral knobs a request sets once, which every
# completion wire maps to its own JSON or refuses. A set option is always
# distinguishable from an unset one, and the stored shape is upstream's.
private alias Options = Crig::Completion::Options::GenerationOptions
private alias Reasoning = Crig::Completion::Options::Reasoning
private alias Effort = Crig::Completion::Options::Effort

describe Crig::Completion::Options::GenerationOptions do
  it "is empty by default and serializes without stop" do
    options = Options.new

    options.default?.should be_true
    options.on_unsupported.should be_nil
    options.unsupported_policy.should eq(Crig::Completion::Options::OnUnsupported::Error)
    JSON.parse(options.to_json).should eq(JSON.parse(%({
      "reasoning": null,
      "cache": null,
      "service_tier": null,
      "verbosity": null,
      "parallel_tool_calls": null,
      "top_p": null,
      "seed": null
    })))
  end

  # A set policy, `Error` included, is a set option (upstream
  # `a_set_policy_is_an_option`): it survives serde and an overlay, and the
  # options are no longer default.
  it "treats a set policy as a set option" do
    explicit = Options.new.on_unsupported(Crig::Completion::Options::OnUnsupported::Error)

    explicit.default?.should be_false
    explicit.unsupported_policy.should eq(Crig::Completion::Options::OnUnsupported::Error)
    JSON.parse(explicit.to_json)["on_unsupported"].should eq("error")
    Options.from_json(explicit.to_json).should eq(explicit)

    agent = Options.new.seed(1).on_unsupported(Crig::Completion::Options::OnUnsupported::Ignore)
    restored = agent.overlay(explicit)
    restored.unsupported_policy.should eq(Crig::Completion::Options::OnUnsupported::Error)
    restored.seed.should eq(1)
    agent.overlay(Options.new).unsupported_policy.should eq(Crig::Completion::Options::OnUnsupported::Ignore)
  end

  it "sets each field and spells them the wire's way" do
    options = Options.new
      .reasoning(Effort::XHigh)
      .cache(Crig::Completion::Options::CacheRetention::Long)
      .service_tier(Crig::Completion::Options::ServiceTier::Flex)
      .verbosity(Crig::Completion::Options::Verbosity::Low)
      .parallel_tool_calls(false)
      .top_p(0.9)
      .seed(7_u64)
      .stop(["END"])
      .on_unsupported(Crig::Completion::Options::OnUnsupported::Ignore)

    options.default?.should be_false
    JSON.parse(options.to_json).should eq(JSON.parse(%({
      "reasoning": {"effort": "xhigh"},
      "cache": "long",
      "service_tier": "flex",
      "verbosity": "low",
      "parallel_tool_calls": false,
      "top_p": 0.9,
      "seed": 7,
      "stop": ["END"],
      "on_unsupported": "ignore"
    })))
    Options.from_json(options.to_json).should eq(options)
  end

  it "reads every field as optional" do
    options = Options.from_json(%({"reasoning": {"budget": {"tokens": 2048}}}))

    options.should eq(Options.new.reasoning(Reasoning.budget(2048)))
    options.reasoning.not_nil!.kind.should eq(Reasoning::Kind::Budget)
    options.reasoning.not_nil!.tokens.should eq(2048)
  end

  # A run's options go on top of an agent's: the run wins where it sets one and
  # the agent's survive everywhere else (upstream
  # `overlay_keeps_what_the_top_layer_leaves_unset`).
  it "overlays without clearing what the top layer leaves unset" do
    agent = Options.new
      .reasoning(Effort::Low)
      .stop(["A"])
      .on_unsupported(Crig::Completion::Options::OnUnsupported::Ignore)
    run = Options.new.top_p(0.2)

    resolved = agent.overlay(run)
    resolved.reasoning.should eq(Reasoning.effort(Effort::Low))
    resolved.top_p.should eq(0.2)
    resolved.stop.should eq(["A"])
    resolved.on_unsupported.should eq(Crig::Completion::Options::OnUnsupported::Ignore)
    agent.overlay(Options.new).should eq(agent)
  end

  # Upstream pins the option set by destructuring the struct with no `..`, so a
  # new field fails to compile there first. Crystal has no such destructuring, so
  # the set is pinned here instead: a new option must be added to this walk.
  it "carries exactly the options this release defines" do
    options = Options.new
    options.responds_to?(:reasoning).should be_true
    options.responds_to?(:cache).should be_true
    options.responds_to?(:service_tier).should be_true
    options.responds_to?(:verbosity).should be_true
    options.responds_to?(:parallel_tool_calls).should be_true
    options.responds_to?(:top_p).should be_true
    options.responds_to?(:seed).should be_true
    options.responds_to?(:stop).should be_true
    options.responds_to?(:on_unsupported).should be_true

    # Every option's wire word, walked so a new member cannot opt out.
    Crig::Completion::Options::Effort.values.map(&.to_wire).sort.should eq(
      ["high", "low", "max", "medium", "minimal", "xhigh"],
    )
    Crig::Completion::Options::CacheRetention.values.map(&.to_wire).sort.should eq(["long", "none", "short"])
    Crig::Completion::Options::ServiceTier.values.map(&.to_wire).sort.should eq(["auto", "default", "flex", "priority"])
    Crig::Completion::Options::Verbosity.values.map(&.to_wire).sort.should eq(["high", "low", "medium"])
    Crig::Completion::Options::OnUnsupported.values.map(&.to_wire).sort.should eq(["error", "ignore"])
  end

  it "states an unsupported option the way upstream does" do
    refusal = Crig::Completion::Options::UnsupportedOption.new("cache", "deepseek", "deepseek-v4", "no cache control")

    refusal.to_s.should eq("`cache` is not supported by deepseek model `deepseek-v4`: no cache control")
    refusal.option.should eq("cache")
    refusal.provider.should eq("deepseek")
    refusal.model.should eq("deepseek-v4")
  end
end
