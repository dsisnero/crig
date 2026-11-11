module Crig
  module Providers
    module Gemini
      # Upstream `image_generation.rs` names no constant of its own: it
      # re-exports `completion::GEMINI_2_5_FLASH_IMAGE`, which this provider
      # already declares. The wire that executes it is `Gemini::Wire::Images`.
    end
  end
end
