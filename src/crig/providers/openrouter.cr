module Crig
  module Providers
    module OpenRouter
      OPENROUTER_API_BASE_URL = "https://openrouter.ai/api/v1"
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
