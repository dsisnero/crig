module Crig
  module Completion
    # A request's or a run's input tokens by how they are billed, plus the
    # token-hours its cache resources were stored. Sum the costs of a run's
    # calls (and of any cache resources beside them) and price the total with
    # `#usd`.
    struct CacheCost
      include JSON::Serializable

      getter uncached_input : Int64
      getter cache_reads : Int64
      getter cache_writes : Int64
      getter storage_token_hours : Float64

      def initialize(
        @uncached_input : Int64 = 0_i64,
        @cache_reads : Int64 = 0_i64,
        @cache_writes : Int64 = 0_i64,
        @storage_token_hours : Float64 = 0.0,
      )
      end

      def self.zero : self
        new
      end

      def self.default : self
        new
      end

      # The billed input of one call: the input neither read from nor written
      # to a cache is `input_tokens - cached_input_tokens -
      # cache_creation_input_tokens`. An unreported counter counts as zero;
      # reads and writes above `input_tokens` leave no uncached input rather
      # than a negative one.
      def self.from_usage(usage : Usage) : self
        input = usage.input_tokens || 0_i64
        cache_reads = usage.cached_input_tokens || 0_i64
        cache_writes = usage.cache_creation_input_tokens || 0_i64
        new(
          uncached_input: {input - cache_reads - cache_writes, 0_i64}.max,
          cache_reads: cache_reads,
          cache_writes: cache_writes,
        )
      end

      # Every input token, however it was billed.
      def prompt_tokens : Int64
        uncached_input + cache_reads + cache_writes
      end

      # Input cost in USD at `rates`: uncached, read, written, and stored.
      def usd(rates : CacheRates) : Float64
        (uncached_input.to_f64 * rates.input +
          cache_reads.to_f64 * rates.cached_read +
          cache_writes.to_f64 * rates.cache_write +
          storage_token_hours * rates.storage_per_hour) / 1e6
      end

      # Input cost in USD at `rates` had every prompt token been uncached.
      def uncached_usd(rates : CacheRates) : Float64
        prompt_tokens.to_f64 * rates.input / 1e6
      end

      # The share of the uncached input cost caching saved: `1 - usd /
      # uncached_usd`. Negative when caching cost more; zero without input.
      def saving(rates : CacheRates) : Float64
        uncached = uncached_usd(rates)
        uncached > 0.0 ? 1.0 - usd(rates) / uncached : 0.0
      end

      def +(other : self) : self
        CacheCost.new(
          uncached_input: uncached_input + other.uncached_input,
          cache_reads: cache_reads + other.cache_reads,
          cache_writes: cache_writes + other.cache_writes,
          storage_token_hours: storage_token_hours + other.storage_token_hours,
        )
      end
    end
  end
end
