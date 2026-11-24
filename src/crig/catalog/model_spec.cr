require "../providers/registry/provider_id"
require "./modalities"
require "./reasoning_support"
require "./cache_support"
require "./pricing"
require "./sampling"
require "./compat"
require "../completion/options/generation_options"
require "../completion/options/unsupported_option"

module Crig
  module Catalog
    # One model's facts: limits, input modalities, the reasoning and caching it
    # takes, and its prices (upstream `catalog::ModelSpec`). Built by `Catalog`
    # from its data; `#validate` checks a request's generation options against it
    # before anything is sent.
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

      # Checks `options` against what the model takes: `reasoning` against
      # `#reasoning` and `cache` against `#caching`. The refusal names the
      # option, the provider's vendor and this model, or nil when the model takes
      # everything the request sets. A reasoning row with no reasoning options
      # refuses every reasoning value (see `ReasoningSupport`).
      def validate(options : Completion::Options::GenerationOptions) : Completion::Options::UnsupportedOption?
        if reasoning = options.reasoning
          if reason = @reasoning.refusal(reasoning)
            return Completion::Options::UnsupportedOption.new(
              "reasoning", @provider.vendor, @id, reason,
            )
          end
        end
        if cache = options.cache
          if reason = @caching.refusal(cache)
            Completion::Options::UnsupportedOption.new("cache", @provider.vendor, @id, reason)
          end
        end
      end
    end
  end
end
