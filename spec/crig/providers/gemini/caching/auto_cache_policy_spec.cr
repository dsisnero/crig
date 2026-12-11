require "../../../../spec_helper"

# The `Auto` caching policy's per-model pricing (upstream
# `providers/gemini/caching.rs`'s `AutoCache::for_model`/`priced`): the
# cached-read ratio comes from the built-in catalog's prices for a priced model,
# and the default stays for a model whose prices cannot be divided.
private alias AutoCache = Crig::Providers::Gemini::Caching::AutoCache

describe Crig::Providers::Gemini::Caching::AutoCache do
  it "pins the default policy a priced model does not change" do
    policy = AutoCache.default

    policy.cached_ratio.should eq(0.1)
    policy.storage_ratio_per_hour.should be_close(0.5 / 0.75, 1e-12)
    policy.min_tokens.should eq(1_024_u64)
  end

  # upstream `a_policy_for_a_model_reads_its_cached_ratio_from_the_catalog`:
  # gemini-2.5-flash prices a cached read at 0.03 against an input price of 0.3.
  it "reads a priced model's cached-read ratio from the catalog" do
    policy = AutoCache.for_model("gemini-2.5-flash")

    policy.cached_ratio.should be_close(0.1, 1e-12)
    AutoCache.for_model("gemini-2.0-flash").cached_ratio.should be_close(0.25, 1e-12)
  end

  # upstream `a_policy_keeps_the_default_ratio_for_prices_it_cannot_divide`: a
  # model with no cached-read price, or none the catalog prices, keeps the
  # default.
  it "keeps the default ratio for prices it cannot divide" do
    AutoCache.for_model("gemini-2.0-flash-lite").cached_ratio.should eq(0.1)
    AutoCache.for_model("a-model-the-catalog-does-not-list").cached_ratio.should eq(0.1)
    AutoCache.priced(Crig::Catalog::Pricing.new(input: 0.0, output: 1.0, cache_read: 0.5)).cached_ratio.should eq(0.1)
    AutoCache.priced(Crig::Catalog::Pricing.new(input: 1.0, output: 1.0, cache_read: -0.5)).cached_ratio.should eq(0.1)
  end
end
