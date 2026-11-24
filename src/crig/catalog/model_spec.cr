require "../providers/registry/provider_id"
require "./modalities"
require "./reasoning_support"
require "./cache_support"
require "./pricing"
require "./sampling"
require "./compat"

module Crig
  module Catalog
    # One model's facts: limits, input modalities, the reasoning and caching it
    # takes, and its prices (upstream `catalog::ModelSpec`). Built by `Catalog`
    # from its data; `#validate` (v0.44.0 Phase 3's next slice) checks a
    # request's generation options against it.
    struct ModelSpec
      # The provider's own model id.
      getter id : String
      # The provider serving the model under `#id`.
      getter provider : Providers::Registry::ProviderId
      # A human-readable name.
      getter display_name : String
      # The most tokens the model reads and writes in one request, if known.
      getter context_window : Int32?
      # The most tokens the model writes in one reply, if known.
      getter max_output_tokens : Int32?
      # What the model reads.
      getter input : Modalities
      # The reasoning the model takes.
      getter reasoning : ReasoningSupport
      # The cache retentions the model honours.
      getter caching : CacheSupport
      # Whether the model calls tools.
      getter? tools : Bool
      # Whether the model constrains its output to a JSON schema.
      getter? structured_output : Bool
      # Prices in USD per million tokens, if known.
      getter pricing : Pricing?
      # Whether the provider has deprecated the model.
      getter? deprecated : Bool
      # When the model takes sampling parameters, or nil when unknown.
      getter sampling : Sampling?
      # Facts the encoders read that no portable field holds.
      getter compat : Compat

      def initialize(
        @id : String,
        @provider : Providers::Registry::ProviderId,
        @display_name : String,
        @input : Modalities = Modalities.new,
        @reasoning : ReasoningSupport = ReasoningSupport.new,
        @caching : CacheSupport = CacheSupport.new,
        @compat : Compat = Compat.new,
        @context_window : Int32? = nil,
        @max_output_tokens : Int32? = nil,
        @tools : Bool = false,
        @structured_output : Bool = false,
        @pricing : Pricing? = nil,
        @deprecated : Bool = false,
        @sampling : Sampling? = nil,
      )
      end
    end
  end
end
