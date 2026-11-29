module Crig
  module Providers
    module XiaomiMimo
      # Whether a `model` the catalog does not list reads images (upstream
      # `providers/xiaomimimo.rs::reads_images`, #2713): only the omni models
      # of the `mimo-v2` line read them.
      def self.reads_images?(model : String) : Bool
        !((model.starts_with?("mimo-v2-") && !model.includes?("omni")) ||
          model.starts_with?("mimo-v2.5-pro"))
      end
    end
  end
end
