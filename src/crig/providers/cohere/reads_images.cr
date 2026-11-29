module Crig
  module Providers
    module Cohere
      # Whether a `model` the catalog does not list reads images (upstream
      # `providers/cohere/mod.rs::reads_images`, #2713): its vision models,
      # by name.
      def self.reads_images?(model : String) : Bool
        model.includes?("vision")
      end
    end
  end
end
