module Crig
  module Providers
    module OpenRouter
      OPENROUTER_API_BASE_URL = "https://openrouter.ai/api/v1"

      # The gateway name OpenRouter relays under (upstream #2580): decoded
      # reasoning is sealed to [`OpenAI::Wire.upstream_reasoning_issuer`] under
      # this gateway, so Claude reasoning is `anthropic` and every other family
      # is `openrouter/<vendor>`.
      GATEWAY = "openrouter"
    end
  end
end

require "./openrouter/client"
require "./openrouter/response_image"
require "./openrouter/completion"
require "./openrouter/embedding"
require "./openrouter/streaming"
require "./openrouter/audio_generation"
require "./openrouter/transcription"
require "./openrouter/model_listing"
