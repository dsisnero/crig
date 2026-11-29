module Crig
  module Providers
    module XAI
      # Whether a `model` the catalog does not list reads images (upstream
      # `providers/xai/mod.rs::reads_images`, #2713): every Grok but the
      # text-only Grok 2 snapshots, the Grok 3 line and the code models.
      def self.reads_images?(model : String) : Bool
        name = model.downcase
        !((name.starts_with?("grok-2") && !name.includes?("vision")) ||
          name.starts_with?("grok-3") ||
          name.starts_with?("grok-code"))
      end
    end
  end
end
