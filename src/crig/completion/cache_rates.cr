module Crig
  module Completion
    # Prices of one model and tier, in USD per 1M tokens (storage: per 1M
    # token-hours). The caller supplies them from the provider's price list;
    # rig has none built in. A provider without a separate write price bills
    # writes at `input`; one without storage leaves `storage_per_hour` at zero.
    struct CacheRates
      include JSON::Serializable

      getter input : Float64
      getter cached_read : Float64
      getter cache_write : Float64
      getter storage_per_hour : Float64

      def initialize(
        @input : Float64 = 0.0,
        @cached_read : Float64 = 0.0,
        @cache_write : Float64 = 0.0,
        @storage_per_hour : Float64 = 0.0,
      )
      end
    end
  end
end
