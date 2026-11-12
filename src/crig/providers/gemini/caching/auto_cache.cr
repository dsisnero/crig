module Crig
  module Providers
    module Gemini
      module Caching
        # The `Auto` caching policy's parameters (upstream `caching::AutoCache`).
        # The price ratios default to gemini-3.8-flash standard prices relative
        # to its input price. Nothing here reads a model name.
        struct AutoCache
          # The shortest TTL a new cache gets, in seconds.
          getter ttl_secs : UInt64
          # Smallest request implicit caching serves (4,096 tokens on Gemini 3).
          getter implicit_floor : UInt64
          # Above this many cacheable tokens the book sends requests inline and
          # lets implicit caching serve them, until implicit caching is seen
          # failing.
          getter implicit_ceiling : UInt64
          # Gemini's minimum cache size.
          getter min_tokens : UInt64
          # The fewest tokens a new cache must add over the one it replaces.
          getter min_gain : UInt64
          # Cached-read price over input price.
          getter cached_ratio : Float64
          # Storage price per hour over input price.
          getter storage_ratio_per_hour : Float64

          def initialize(
            @ttl_secs : UInt64 = 60_u64 * 60_u64,
            @implicit_floor : UInt64 = 4_096_u64,
            @implicit_ceiling : UInt64 = 16_000_u64,
            @min_tokens : UInt64 = 1_024_u64,
            @min_gain : UInt64 = 256_u64,
            @cached_ratio : Float64 = 0.1,
            @storage_ratio_per_hour : Float64 = 0.5 / 0.75,
          )
          end

          def self.default : self
            new
          end
        end
      end
    end
  end
end
