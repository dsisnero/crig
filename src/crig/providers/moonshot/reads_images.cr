module Crig
  module Providers
    module Moonshot
      # Whether a `model` the catalog does not list reads images (upstream
      # `providers/moonshot.rs::reads_images`, #2713): every Kimi but the K2
      # line and the `moonshot-v1` models that are not vision ones.
      def self.reads_images?(model : String) : Bool
        !(model == "kimi-k2" ||
          model.starts_with?("kimi-k2-") ||
          (model.starts_with?("moonshot-v1") && !model.includes?("vision")))
      end
    end
  end
end
