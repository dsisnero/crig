require "../../spec_helper"

# The checked-in catalog data is the pin's, verbatim, and it reads whole. It is
# data, not code: to re-sync it, copy
# `vendor/rig/crates/rig-core/src/catalog/models.json` from the pinned release
# over `src/crig/catalog/models.json` and change nothing else — a re-pin is the
# only reason it moves, and the first cell below fails if the copy and the pin
# disagree.
module Crig::Catalog
  describe "the checked-in catalog data" do
    it "is the pinned tree's models.json, byte for byte" do
      pinned = File.join(
        __DIR__, "..", "..", "..",
        "vendor", "rig", "crates", "rig-core", "src", "catalog", "models.json",
      )

      File.read(pinned).should eq(BUILTIN)
    end

    it "loads whole, sorted by vendor and id, with no duplicate" do
      catalog = Catalog.from_json(BUILTIN)
      specs = catalog.to_a

      specs.size.should eq(1422)
      # `builtin` is the same data, built once.
      Catalog.builtin.to_a.size.should eq(specs.size)
      Catalog.builtin.to_a.should eq(specs)

      # Sorted by vendor then id, and therefore unique.
      keys = specs.map { |spec| {spec.provider.vendor, spec.id} }
      keys.should eq(keys.sort)
      keys.uniq.size.should eq(keys.size)
    end

    it "files every table under a vendor this build can name" do
      data = JSON.parse(BUILTIN).as_h
      data.size.should eq(28), "provider tables in the data"

      vendors = Catalog.builtin.map(&.provider.vendor).uniq.sort
      vendors.size.should eq(26)
      # Two of the data's tables are skipped: `cohere` and `ollama` are not
      # `ProviderId` selections in this build. Upstream reads both through
      # OpenAI's chat types (v0.44.0's OpenAI-compatible read-through), which is
      # `plans/v44.md` Phase 11's; when it lands they register and their 70 rows
      # join the catalog without touching this slice.
      skipped = data.keys.reject do |key|
        Crig::Providers::Registry::ProviderId.catalog(Catalog.vendor_of(key))
      end
      skipped.sort.should eq(%w[cohere ollama])

      # Every kept table's rows are in the catalog: none is dropped silently.
      kept = data.keys.reject { |key| skipped.includes?(key) }
      rows = kept.sum { |key| data[key]["models"].as_h.size }
      rows.should eq(1422)
    end

    it "spells a section key as a rig vendor name, renaming models.dev's own" do
      # The checked-in data is already written in rig's vendor names...
      data_keys = JSON.parse(BUILTIN).as_h.keys
      data_keys.each { |key| Catalog.vendor_of(key).should eq(key) }

      # ...and a raw models.dev key still reads, by the nine renames.
      {
        "azure"          => "azure.openai",
        "google"         => "gcp.gemini",
        "google-vertex"  => "vertexai",
        "amazon-bedrock" => "aws_bedrock",
        "togetherai"     => "together",
        "moonshotai"     => "moonshot",
        "xiaomi"         => "xiaomimimo",
        "ollama-cloud"   => "ollama",
        "github-copilot" => "copilot",
      }.each do |models_dev, vendor|
        Catalog.vendor_of(models_dev).should eq(vendor)
      end
      Catalog.vendor_of("openai").should eq("openai")
    end

    it "carries a known row's facts" do
      provider = Crig::Providers::Registry::ProviderId.catalog("anthropic").not_nil!
      spec = Catalog.builtin.get(provider, "claude-sonnet-4-5-20250929").not_nil!

      spec.display_name.should eq("Claude Sonnet 4.5")
      spec.context_window.should eq(1_000_000)
      spec.max_output_tokens.should eq(64_000)
      spec.input.image?.should be_true
      spec.input.pdf?.should be_true
      spec.tools?.should be_true
      spec.pricing.not_nil!.input.should eq(3.0)
      spec.caching.retention.should eq([
        Completion::Options::CacheRetention::None,
        Completion::Options::CacheRetention::Short,
        Completion::Options::CacheRetention::Long,
      ])
    end
  end
end
