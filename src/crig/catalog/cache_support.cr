require "../completion/options/cache_retention"

module Crig
  module Catalog
    # The cache retentions a model honours (upstream `catalog::CacheSupport`).
    # Empty means the catalog does not know, in which case nothing is refused.
    struct CacheSupport
      # The `CacheRetention` values the model honours.
      getter retention : Array(Completion::Options::CacheRetention)

      def initialize(
        @retention : Array(Completion::Options::CacheRetention) = [] of Completion::Options::CacheRetention,
      )
      end
    end
  end
end
