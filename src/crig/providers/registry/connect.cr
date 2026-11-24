require "./model_selector"
require "./provider_config"

module Crig
  module Providers
    module Registry
      # The completion model `selector` names, credentialed with `api_key`,
      # sending through `http` (upstream `providers::registry::connect` and
      # `connect_with`, #2750). Upstream's two doors differ only in holding a
      # shared client; every door in this port takes its transport seam, so one
      # door answers both.
      def self.connect(
        selector : ModelSelector,
        api_key : String | Crig::Wire::Secret,
        http,
      )
        reference = selector.provider_ref
        reference.config(api_key).completion_model(reference.model, http)
      end

      # `connect` for a catalog entry.
      def self.connect(
        spec : Crig::Catalog::ModelSpec,
        api_key : String | Crig::Wire::Secret,
        http,
      )
        connect(ModelSelector.spec(spec), api_key, http)
      end

      # `connect` for a reference spelled `vendor/model` or
      # `vendor[/format]:model`.
      def self.connect(
        reference : String,
        api_key : String | Crig::Wire::Secret,
        http,
      )
        connect(ModelSelector.reference(reference), api_key, http)
      end

      # `connect` for a model label a runtime resolves.
      def self.connect(
        reference : Crig::Completion::ModelRef,
        api_key : String | Crig::Wire::Secret,
        http,
      )
        connect(ModelSelector.reference(reference), api_key, http)
      end
    end
  end
end
