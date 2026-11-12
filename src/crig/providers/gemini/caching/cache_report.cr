module Crig
  module Providers
    module Gemini
      module Caching
        # What the book's caches did and cost, for pricing a run (upstream
        # `caching::CacheReport`). Creation is billed like input (`tokens` ×
        # input price); storage is `token_hours` × the storage price.
        class CacheReport
          # Every cache created, in order.
          getter created : Array(CreatedCache)
          # How many requests read each cache, by name.
          getter reads : Hash(String, Int64)
          # Caches the book deleted, by name.
          getter retired : Array(String)
          # Caches that answered 403 and were forgotten, by name.
          getter lost : Array(String)
          # Σ tokens × hours each cache lived, until it was deleted, lost or
          # expired, or until now for a live one.
          property token_hours : Float64
          # The caches still live.
          property live : Array(Lease)

          def initialize(
            @created : Array(CreatedCache) = [] of CreatedCache,
            @reads : Hash(String, Int64) = {} of String => Int64,
            @retired : Array(String) = [] of String,
            @lost : Array(String) = [] of String,
            @token_hours : Float64 = 0.0,
            @live : Array(Lease) = [] of Lease,
          )
          end

          # The book's caches as billed beside the calls: every created token as
          # a cache write (priced at the input price) and the storage hours. Add
          # it to the calls' `CacheCost.from_usage` to price a run.
          def to_cache_cost : Crig::Completion::CacheCost
            Crig::Completion::CacheCost.new(
              cache_writes: @created.sum(0_i64, &.tokens.to_i64),
              storage_token_hours: @token_hours,
            )
          end
        end
      end
    end
  end
end
