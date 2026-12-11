module Crig
  module Providers
    module Gemini
      module Caching
        # The `Auto` caching policy's parameters (upstream `caching::AutoCache`).
        # The price ratios default to gemini-3.8-flash standard prices relative
        # to its input price; `for_model` reads the model's own cached-read ratio
        # from the catalog instead.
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

          # The default policy with the cached-read ratio of the Gemini API's
          # `model` from the built-in catalog's pricing (upstream
          # `AutoCache::for_model`). A model the catalog does not price keeps
          # the default ratio.
          def self.for_model(model : String) : self
            priced(Crig::Catalog::Catalog.lookup(Gemini::PROVIDER_NAME, model).try(&.pricing))
          end

          # The default policy with the cached-read ratio of `pricing`. Without
          # a cached-read price, with a negative one, or with no positive input
          # price to divide by, the default ratio stays (upstream `priced`).
          def self.priced(pricing : Crig::Catalog::Pricing?) : self
            default = new
            ratio = nil.as(Float64?)
            if price = pricing
              read = price.cache_read
              if !read.nil? && read.as(Float64) >= 0.0 && price.input > 0.0
                ratio = read.as(Float64) / price.input
              end
            end
            new(cached_ratio: ratio || default.cached_ratio)
          end
        end
      end
    end
  end
end
