module Crig
  module Providers
    module MiniMax
      # Whether a `model` the catalog does not list reads images (upstream
      # `providers/minimax.rs::reads_images`, #2713): the M2 line is text only.
      def self.reads_images?(model : String) : Bool
        !model.downcase.starts_with?("minimax-m2")
      end
    end
  end
end
