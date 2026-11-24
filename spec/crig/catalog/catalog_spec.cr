require "../../spec_helper"

# Ported from `catalog/tests.rs` (upstream v0.44.0): what the catalog promises
# about lookups — a reference names a vendor and a model, the encoders find a
# dated snapshot by its model, an override wins field by field, and an id the
# catalog does not list is read by its vendor's rule.
private def catalog_spec_entry(
  catalog : Crig::Catalog::Catalog,
  vendor : String,
  model : String,
) : Crig::Catalog::ModelSpec
  provider = Crig::Providers::Registry::ProviderId.catalog(vendor) ||
             raise "#{vendor} is a vendor this build knows"
  catalog.get(provider, model) || raise "#{vendor}/#{model} is listed"
end

module Crig::Catalog
  describe Catalog do
    it "reads a reference as a vendor and a model" do
      catalog = Catalog.from_json(Crig::CatalogSample::JSON)

      # `vendor/model`, `vendor:model`, and the qualified selection.
      %w[anthropic/claude-x anthropic:claude-x anthropic/anthropic:claude-x].each do |reference|
        catalog.resolve(reference).not_nil!.id.should eq("claude-x")
      end
      # A `:` inside the model id leaves `vendor/model` as the reading.
      catalog.resolve("aws_bedrock/us.anthropic.claude-x-v1:0")
        .not_nil!.provider.vendor.should eq("aws_bedrock")
      %w[claude-x anthropic/ /claude-x anthropic/claude-x-1].each do |missing|
        catalog.resolve(missing).should be_nil
      end
      catalog.resolve("").should be_nil

      # OpenRouter lists a model whose id holds a `/`.
      openrouter = Catalog.builtin.resolve("openrouter/anthropic/claude-sonnet-4.5").not_nil!
      openrouter.id.should eq("anthropic/claude-sonnet-4.5")
    end

    it "lay an override over the built-in row field by field" do
      overrides = Catalog.from_json(<<-JSON)
        {"anthropic": {"models": {
          "claude-x": {"limit": {"output": 128000}, "cost": {"input": 5}, "rig": {"binds_context": true}},
          "claude-y": {"name": "Claude Y"}
        }}}
        JSON
      catalog = Catalog.from_json(Crig::CatalogSample::JSON).merge(overrides)

      claude = catalog_spec_entry(catalog, "anthropic", "claude-x")
      claude.max_output_tokens.should eq(128_000)
      # The untouched fields are the base row's.
      claude.context_window.should eq(200_000)
      claude.reasoning.budget.should eq(1024..128_000)
      claude.pricing.not_nil!.input.should eq(5.0)
      claude.pricing.not_nil!.output.should eq(15.0)
      claude.compat.binds_context?.should be_true
      claude.compat.adaptive_thinking?.should be_true
      claude.reasoning.default.should eq(Completion::Options::Effort::High)
      catalog_spec_entry(catalog, "anthropic", "claude-y").display_name.should eq("Claude Y")
      catalog.to_a.size.should eq(5)
    end

    it "finds a dated snapshot by its model" do
      catalog = Catalog.from_json(Crig::CatalogSample::JSON)

      %w[claude-x claude-x-20251001 claude-x-2025-10-01].each do |model|
        catalog.find_vendor("anthropic", model).not_nil!.id.should eq("claude-x")
      end
      # Another spelling is not a dated snapshot.
      %w[claude-x-1 claude-x-2025101 claude-x-0 claude-x-25-10-01].each do |model|
        catalog.find_vendor("anthropic", model).should be_nil
      end
    end

    it "find every row and its dated snapshots" do
      catalog = Catalog.builtin
      rows = 0

      catalog.each do |spec|
        found = catalog.find(spec.provider, spec.id)
        found.not_nil!.id.should eq(spec.id)
        catalog.find(spec.provider, spec.id).should eq(catalog.get(spec.provider, spec.id))
        {"#{spec.id}-20260601", "#{spec.id}-2026-06-01"}.each do |dated|
          listed = catalog.get(spec.provider, dated).try(&.id)
          catalog.find(spec.provider, dated).try(&.id).should eq(listed || spec.id)
        end
        rows += 1
      end

      rows.should be > 0
    end

    it "agrees with the snapshot lookup up to a suffix past the date" do
      catalog = Catalog.builtin

      catalog.each do |spec|
        vendor = spec.provider.vendor
        [spec.id, "#{spec.id}-20260601"].each do |model|
          Catalog.lookup_snapshot(vendor, model).try(&.id)
            .should eq(catalog.find(spec.provider, model).try(&.id))
        end
      end

      # A suffix after the date is a snapshot for the encoder lookup and not a
      # model of its own, so the two stay apart.
      past_the_date = "claude-opus-5-5-20260601-v1:0"
      Catalog.lookup_snapshot("anthropic", past_the_date).should_not be_nil
      Catalog.builtin.find(
        Crig::Providers::Registry::ProviderId.catalog("anthropic").not_nil!, past_the_date
      ).should be_nil
    end

    it "reads any suffix from a date as a snapshot, the longest listed id winning" do
      id = ->(model : String) { Catalog.lookup_snapshot("anthropic", model).try(&.id) }

      id.call("claude-opus-5-5").should eq("claude-opus-5-5")
      id.call("claude-opus-5-5-20260601").should eq("claude-opus-5-5")
      id.call("claude-opus-5-5-20260601-v1:0").should eq("claude-opus-5-5")
      id.call("claude-opus-5-20260601").should eq("claude-opus-5")
      id.call("claude-opus-5.5").should be_nil
      id.call("claude-opus-5-5-latest").should be_nil
    end

    it "reads images from the entry, or by the vendor's rule for an unlisted id" do
      # A listed id says what it reads, so the rule is never consulted.
      Catalog.reads_images_or("openai", "gpt-3.5-turbo") { true }.should be_false
      Catalog.reads_images_or("openai", "gpt-4o") { false }.should be_true
      # An unlisted id keeps its vendor's naming rule — never a default.
      Catalog.reads_images_or("minimax", "minimax-m2.5") { false }.should be_false
      Catalog.reads_images_or("minimax", "minimax-m2.5") { true }.should be_true
    end
  end
end
