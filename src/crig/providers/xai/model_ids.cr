module Crig
  module Providers
    module XAI
      # xAI's text-to-speech model identifier (upstream
      # `xai/audio_generation.rs`). The speech encoder omits the model field and
      # addresses the voice with `voice_id`, defaulting to `eve`.
      TTS_1 = "tts-1"
    end
  end
end
