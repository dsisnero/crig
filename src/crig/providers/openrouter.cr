module Crig
  module Providers
    module OpenRouter
      OPENROUTER_API_BASE_URL = "https://openrouter.ai/api/v1"

      # The provider key: the dialect name, a reply's `Origin::provider` and the
      # typed provider-options key (upstream `providers/openrouter/mod.rs`).
      PROVIDER_NAME = "openrouter"
    end
  end
end

require "./openrouter/client"
require "./openrouter/response_image"
require "./openrouter/provider_preferences"
require "./openrouter/completion"
require "./openrouter/embedding"
require "./openrouter/audio_generation"
require "./openrouter/transcription"
require "./openrouter/model_listing"
