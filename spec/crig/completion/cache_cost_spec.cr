require "../../spec_helper"

def rates
  Crig::Completion::CacheRates.new(
    input: 4.0,
    cached_read: 0.2,
    cache_write: 5.0,
    storage_per_hour: 1.0
  )
end

def usage(input : UInt64, cached : UInt64, written : UInt64)
  Crig::Completion::Usage.new(
    input_tokens: input,
    cached_input_tokens: cached,
    cache_creation_input_tokens: written
  )
end

describe Crig::Completion::CacheCost do
  describe ".from_usage" do
    it "takes reads and writes out of input" do
      cost = Crig::Completion::CacheCost.from_usage(usage(1_000, 900, 90))
      cost.should eq(Crig::Completion::CacheCost.new(
        uncached_input: 10,
        cache_reads: 900,
        cache_writes: 90,
        storage_token_hours: 0.0
      ))
      cost.prompt_tokens.should eq(1_000)
    end

    it "treats absent counters as zero and never underflows" do
      cost = Crig::Completion::CacheCost.from_usage(Crig::Completion::Usage.new)
      cost.should eq(Crig::Completion::CacheCost.default)
      cost.saving(rates).abs.should be_close(0.0, 1e-9)

      cost = Crig::Completion::CacheCost.from_usage(usage(100, 200, 0))
      cost.uncached_input.should eq(0)
    end
  end

  describe "pricing" do
    it "prices every part at its rate" do
      cost = Crig::Completion::CacheCost.new(
        uncached_input: 1_000_000,
        cache_reads: 2_000_000,
        cache_writes: 1_000_000,
        storage_token_hours: 500_000.0
      )
      cost.usd(rates).should be_close(4.0 + 0.4 + 5.0 + 0.5, 1e-9)
      cost.uncached_usd(rates).should be_close(16.0, 1e-9)
      cost.saving(rates).should be_close(1.0 - 9.9 / 16.0, 1e-9)
    end

    it "reports no savings without input" do
      cost = Crig::Completion::CacheCost.default
      cost.saving(rates).should be_close(0.0, 1e-9)
    end
  end

  describe "run arithmetic" do
    it "sums a run of calls and cache resources" do
      calls = [
        Crig::Completion::CacheCost.from_usage(usage(1_000, 0, 990)),
        Crig::Completion::CacheCost.from_usage(usage(1_050, 990, 50)),
      ]
      storage = Crig::Completion::CacheCost.new(storage_token_hours: 2.5)
      run = calls.sum + storage

      run.should eq(Crig::Completion::CacheCost.new(
        uncached_input: 20,
        cache_reads: 990,
        cache_writes: 1_040,
        storage_token_hours: 2.5
      ))
    end
  end

  describe "serialization" do
    it "round-trips via JSON" do
      cost = Crig::Completion::CacheCost.new(
        uncached_input: 10,
        cache_reads: 900,
        cache_writes: 90,
        storage_token_hours: 2.5
      )
      Crig::Completion::CacheCost.from_json(cost.to_json).should eq(cost)
    end
  end
end
