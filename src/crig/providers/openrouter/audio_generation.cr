module Crig
  module Providers
    module OpenRouter
      GPT_4O_MINI_TTS  = "openai/gpt-4o-mini-tts-2025-12-15"
      VOXTRAL_MINI_TTS = "mistralai/voxtral-mini-tts-2603"
      KOKORO_82M       = "hexgrad/kokoro-82m"
    end
  end
end

require "./audio_generation_model"
require "./client_media"
