module Crig
  module Providers
    module Registry
      # A provider the model catalog files models under that the registry cannot
      # configure (upstream `providers::registry::CatalogOnly`): an SDK-backed or
      # local provider in a companion crate, or one that serves no completions.
      # A `ProviderId` naming one has no format and no preset; `connect` refuses
      # it by the `home` named here.
      struct CatalogOnly
        # The provider's own descriptor name.
        getter vendor : String
        # Where its models are served from.
        getter home : String
        # Whether it needs a credential.
        getter? credential : Bool

        def initialize(@vendor : String, @home : String, @credential : Bool)
        end

        # Every catalog-only provider this build knows, in upstream's order.
        ALL = [
          new("aws_bedrock", "the `rig-bedrock` crate", true),
          new("vertexai", "the `rig-vertexai` crate", true),
          new("gemini-grpc", "the `rig-gemini-grpc` crate", true),
          new("candle", "the `rig-candle` crate", false),
          new(
            "voyageai",
            "`rig_core::providers::voyageai`, which serves embeddings and reranking only",
            true,
          ),
        ]

        # The catalog-only provider named `vendor`, or nil when this build knows
        # no such provider — including when `vendor` is one the registry
        # configures, which is a selection rather than a catalog-only provider.
        def self.find(vendor : String) : self?
          ALL.find { |provider| provider.vendor == vendor }
        end
      end
    end
  end
end
