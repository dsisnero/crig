require "../../spec_helper"

# Ported from `catalog/tests.rs` (upstream v0.44.0): a models.dev row becomes a
# `ModelSpec` with every fact rig reads, an unknown `rig` fact is an error, and a
# model of a provider the registry cannot configure keeps its entry.
private def catalog_spec_row(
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
    it "reads a models.dev row into a spec" do
      catalog = Catalog.from_json(Crig::CatalogSample::JSON)
      claude = catalog_spec_row(catalog, "anthropic", "claude-x")

      claude.display_name.should eq("Claude X")
      claude.context_window.should eq(200_000)
      claude.max_output_tokens.should eq(64_000)
      claude.input.text?.should be_true
      claude.input.image?.should be_true
      claude.input.pdf?.should be_true
      claude.input.audio?.should be_false
      claude.input.video?.should be_false
      claude.tools?.should be_true
      claude.structured_output?.should be_false
      claude.deprecated?.should be_false
      claude.reasoning.supported?.should be_true
      claude.reasoning.levels.should eq([
        Completion::Options::Effort::Low,
        Completion::Options::Effort::Medium,
        Completion::Options::Effort::High,
        Completion::Options::Effort::Max,
      ])
      # `budget_tokens` states no max, so the output limit is it.
      claude.reasoning.budget.should eq(1024..64_000)
      claude.reasoning.can_disable?.should be_false
      claude.reasoning.default.should eq(Completion::Options::Effort::High)
      claude.caching.retention.should eq([
        Completion::Options::CacheRetention::None,
        Completion::Options::CacheRetention::Short,
        Completion::Options::CacheRetention::Long,
      ])
      claude.compat.adaptive_thinking?.should be_true
      claude.compat.binds_context?.should be_false
      pricing = claude.pricing.not_nil!
      pricing.input.should eq(3.0)
      pricing.output.should eq(15.0)
      pricing.cache_read.should eq(0.3)
      pricing.cache_write.should be_nil

      gemini = catalog_spec_row(catalog, "gcp.gemini", "gemini-x")
      # A toggle turns it off.
      gemini.reasoning.can_disable?.should be_true
      gemini.reasoning.budget.should eq(0..24_576)
      gemini.deprecated?.should be_true
      gemini.pricing.should be_nil

      qwen = catalog_spec_row(catalog, "groq", "qwen-x")
      qwen.reasoning.levels.should eq([
        Completion::Options::Effort::Low,
        Completion::Options::Effort::High,
      ])
      qwen.reasoning.can_disable?.should be_true

      # A provider rig does not serve is skipped.
      catalog.to_a.size.should eq(4)
    end

    it "refuses an unknown rig fact and text that is no catalog" do
      json = %({"anthropic": {"models": {"m": {"rig": {"adaptive": true}}}}})
      error = expect_raises(CatalogError) { Catalog.from_json(json) }
      # The `rig` object decodes strictly, so a misspelt fact is named.
      (error.message || "").should contain("adaptive")

      expect_raises(CatalogError) { Catalog.from_json("[]") }
      expect_raises(CatalogError) { Catalog.from_json("{") }
      # A row or a price of the wrong type is the same failure.
      expect_raises(CatalogError) { Catalog.from_json(%({"anthropic": {"models": {"m": {"name": 3}}}})) }
    end

    it "keeps a catalog-only provider's entries, which have no preset" do
      catalog = Catalog.from_json(Crig::CatalogSample::JSON)
      bedrock = catalog_spec_row(catalog, "aws_bedrock", "us.anthropic.claude-x-v1:0")

      bedrock.provider.registered?.should be_false
      bedrock.provider.format.should be_nil
      bedrock.provider.to_s.should eq("aws_bedrock")
      bedrock.provider.config("key").should be_nil
      # The stored vendor name reads back as the same id.
      Crig::Providers::Registry::ProviderId.from_json(%("aws_bedrock")).should eq(bedrock.provider)
    end
  end
end
