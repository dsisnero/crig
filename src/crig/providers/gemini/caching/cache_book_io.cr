require "log"

module Crig
  module Providers
    module Gemini
      module Caching
        # The cache book's I/O against the `cachedContents` resource (upstream
        # `client/gemini_caching.rs`'s `prove` and `close`). What to read,
        # create and retire is decided by `CacheBook#plan` from bytes alone; this
        # is the part that asks Google, through the `cachedContents` model the
        # provider builds.
        class CacheBook
          # Keep each lease only if Google still has a cache under its name whose
          # display name ends with the lease's digest, and forget the rest.
          # Returns how many survived.
          #
          # A checkpoint stores `leases` beside a run; a new book in a new
          # process calls this before reading, so a cache that expired or was
          # deleted elsewhere is not named again.
          def prove(
            caches : Crig::Driver::Model(Crig::Providers::Gemini::Wire::CachedContents, T),
          ) : Int32 forall T
            survived = 0
            leases.each do |lease|
              alive =
                begin
                  cache = caches.get_cached_content(lease.name)
                  display_name = cache.display_name
                  !display_name.nil? && display_name.ends_with?(RequestBody.short_digest(lease.digest))
                rescue Crig::ProviderError
                  false
                end
              if alive
                survived += 1
              else
                lost(lease)
              end
            end
            survived
          end

          # Delete every cache the book still holds. A cache already gone (403
          # or 404) counts as deleted, as upstream states it.
          def close(
            caches : Crig::Driver::Model(Crig::Providers::Gemini::Wire::CachedContents, T),
          ) : Nil forall T
            leases.each do |lease|
              gone =
                begin
                  caches.delete_cached_content(lease.name)
                  true
                rescue error : Crig::ProviderError
                  # A cache already gone (403/404) counts as deleted.
                  error.cache_expired?
                end
              unless gone
                Log.warn do
                  "gemini cache delete failed for #{lease.name}"
                end
              end
              retired(lease)
            end
          end
        end
      end
    end
  end
end
