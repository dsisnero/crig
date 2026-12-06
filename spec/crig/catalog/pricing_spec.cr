require "../../spec_helper"

# `Pricing#cost` prices a usage at the catalog's rates (upstream
# `catalog::spec::Pricing::cost`, v0.44.0). No upstream cell drives it directly —
# it is reached through the catalog-priced cost path `plans/v44.md` Phase 3
# registers — so these cells pin the arithmetic its doc comment states.
private def pricing_spec_usage(
  input : UInt64?,
  output : UInt64?,
  read : UInt64? = nil,
  written : UInt64? = nil,
) : Crig::Completion::Usage
  Crig::Completion::Usage.new(
    input_tokens: input,
    output_tokens: output,
    cached_input_tokens: read,
    cache_creation_input_tokens: written,
  )
end

module Crig::Catalog
  describe Pricing do
    it "prices uncached input and output per million tokens" do
      pricing = Pricing.new(input: 3.0, output: 15.0)

      cost = pricing.cost(pricing_spec_usage(1_000_000_u64, 100_000_u64)).not_nil!
      cost.input.should eq(3.0)
      cost.output.should eq(1.5)
      # No cache price of its own: a cache part is charged at the input price,
      # and no cached token means no charge.
      cost.cache_read.should eq(0.0)
      cost.cache_write.should eq(0.0)
      cost.total.should eq(4.5)
    end

    it "prices a cache read and write at their own rate, or the input's" do
      priced = Pricing.new(input: 3.0, output: 15.0, cache_read: 0.3, cache_write: 3.75)

      cost = priced.cost(
        pricing_spec_usage(1_000_000_u64, 0_u64, read: 400_000_u64, written: 100_000_u64),
      ).not_nil!
      # Uncached input is 1,000,000 - 400,000 - 100,000 tokens.
      cost.input.should eq(1.5)
      cost.cache_read.should eq(0.12)
      cost.cache_write.should eq(0.375)
      cost.total.should eq(1.995)

      # A catalog that lists no write price bills writes at the input price.
      unpriced = Pricing.new(input: 3.0, output: 15.0, cache_read: 0.3)
      unpriced.cost(pricing_spec_usage(0_u64, 0_u64, written: 1_000_000_u64))
        .not_nil!.cache_write.should eq(3.0)
    end

    it "prices nothing without both counters, and never a negative input" do
      pricing = Pricing.new(input: 3.0, output: 15.0)

      pricing.cost(pricing_spec_usage(nil, 10_u64)).should be_nil
      pricing.cost(pricing_spec_usage(10_u64, nil)).should be_nil
      pricing.cost(pricing_spec_usage(nil, nil)).should be_nil

      # Cache reads and writes above the input tokens leave no uncached input
      # rather than a negative one.
      over = pricing.cost(pricing_spec_usage(10_u64, 0_u64, read: 20_u64)).not_nil!
      over.input.should eq(0.0)
    end
  end
end
