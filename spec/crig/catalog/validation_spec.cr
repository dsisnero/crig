require "../../spec_helper"

# Ported from `catalog/tests.rs` (upstream v0.44.0): `ModelSpec#validate` refuses
# what the model does not take, naming the option, the provider, the model and
# the reason. An empty cache-retention list means "the catalog does not know" and
# refuses nothing, while a model that does not reason refuses every effort.
private alias Options = Crig::Completion::Options::GenerationOptions
private alias Reasoning = Crig::Completion::Options::Reasoning
private alias Effort = Crig::Completion::Options::Effort
private alias CacheRetention = Crig::Completion::Options::CacheRetention

private def validation_spec_entry(
  catalog : Crig::Catalog::Catalog,
  vendor : String,
  model : String,
) : Crig::Catalog::ModelSpec
  provider = Crig::Providers::Registry::ProviderId.catalog(vendor) ||
             raise "#{vendor} is a vendor this build knows"
  catalog.get(provider, model) || raise "#{vendor}/#{model} is listed"
end

module Crig::Catalog
  describe ModelSpec do
    it "refuses what the model does not take" do
      catalog = Catalog.from_json(Crig::CatalogSample::JSON)
      claude = validation_spec_entry(catalog, "anthropic", "claude-x")

      claude.validate(Options.new.reasoning(Effort::High)).should be_nil
      claude.validate(Options.new.reasoning(Reasoning.budget(2048))).should be_nil

      refused = claude.validate(Options.new.reasoning(Effort::XHigh)).not_nil!
      refused.option.should eq("reasoning")
      refused.provider.should eq("anthropic")
      refused.model.should eq("claude-x")
      refused.reason.should contain("`xhigh`")
      refused.message.should eq(
        "`reasoning` is not supported by anthropic model `claude-x`: " \
        "the model has no `xhigh` effort level",
      )

      # `claude-x` lists no `toggle` and no `none` value, so reasoning cannot be
      # turned off, and a budget below the minimum is outside its range.
      claude.validate(Options.new.reasoning(Reasoning.off)).not_nil!.reason.should eq(
        "reasoning cannot be turned off on this model",
      )
      claude.validate(Options.new.reasoning(Reasoning.budget(512))).not_nil!.reason.should eq(
        "the model takes a reasoning budget from 1024 to 64000 tokens",
      )
      # An empty retention list is "the catalog does not know", not "no caching".
      claude.validate(Options.new.cache(CacheRetention::Long)).should be_nil

      gemini = validation_spec_entry(catalog, "gcp.gemini", "gemini-x")
      # A `toggle` turns reasoning off, so `off` is not refused.
      gemini.validate(Options.new.reasoning(Reasoning.off)).should be_nil
      gemini.validate(Options.new.reasoning(Effort::Low)).not_nil!.reason.should eq(
        "the model takes a reasoning budget, not an effort level",
      )
      gemini.validate(Options.new.reasoning(Reasoning.budget(30_000))).not_nil!.reason.should eq(
        "the model takes a reasoning budget from 0 to 24576 tokens",
      )
      gemini.validate(Options.new.cache(CacheRetention::Long)).should be_nil

      bedrock = validation_spec_entry(catalog, "aws_bedrock", "us.anthropic.claude-x-v1:0")
      # A model that does not reason takes no reasoning at all — not even `off`.
      bedrock.validate(Options.new.reasoning(Reasoning.off)).should be_nil
      bedrock.validate(Options.new.reasoning(Effort::Low)).not_nil!.reason.should eq(
        "the model does not reason",
      )
    end

    it "names the remaining reasons it can refuse" do
      catalog = Catalog.from_json(<<-JSON)
        {"openai": {"models": {
          "silent-x": {"reasoning": true},
          "effort-x": {"reasoning": true, "reasoning_options": [{"type": "effort", "values": ["low"]}]}
        }}}
        JSON

      # Reasoning is supported, but the row lists no options: no level, no
      # budget, and no way to turn it off.
      silent = validation_spec_entry(catalog, "openai", "silent-x")
      silent.validate(Options.new.reasoning(Effort::Low)).not_nil!.reason.should eq(
        "the model takes no effort level",
      )
      silent.validate(Options.new.reasoning(Reasoning.budget(100))).not_nil!.reason.should eq(
        "the model takes no reasoning budget",
      )

      # A model with effort levels takes no budget.
      effort = validation_spec_entry(catalog, "openai", "effort-x")
      effort.validate(Options.new.reasoning(Reasoning.budget(100))).not_nil!.reason.should eq(
        "the model takes an effort level, not a reasoning budget",
      )
    end

    it "refuses a cache retention the model does not honour" do
      catalog = Catalog.from_json(
        %({"openai": {"models": {"m": {"rig": {"cache": ["short"]}}}}})
      )
      model = validation_spec_entry(catalog, "openai", "m")

      refused = model.validate(Options.new.cache(CacheRetention::Long)).not_nil!
      refused.option.should eq("cache")
      refused.reason.should contain("`long`")
      refused.message.should eq(
        "`cache` is not supported by openai model `m`: " \
        "the model does not honour `long` cache retention",
      )
      model.validate(Options.new.cache(CacheRetention::Short)).should be_nil
      model.validate(Options.new.cache(CacheRetention::None)).not_nil!.reason.should contain(
        "`none`",
      )
    end
  end
end
