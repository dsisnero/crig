module Crig
  module Providers
    module ZAI
      # Whether a `model` the catalog does not list reads images (upstream
      # `providers/zai.rs::reads_images`, #2713): the vision GLMs, `glm-<n>.<v>`
      # whose version part starts with a `v`.
      def self.reads_images?(model : String) : Bool
        return false unless model.starts_with?("glm-")

        model.lchop("glm-").lstrip("0123456789.").starts_with?("v")
      end
    end
  end
end
