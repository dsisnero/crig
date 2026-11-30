module Crig
  module Providers
    module XAI
      GROK_2_1212        = "grok-2-1212"
      GROK_2_VISION_1212 = "grok-2-vision-1212"
      GROK_3             = "grok-3"
      GROK_3_FAST        = "grok-3-fast"
      GROK_3_MINI        = "grok-3-mini"
      GROK_3_MINI_FAST   = "grok-3-mini-fast"
      GROK_2_IMAGE_1212  = "grok-2-image-1212"
      GROK_4             = "grok-4-0709"

      # xAI's text-to-speech model identifier (upstream
      # `xai/audio_generation.rs`). The speech encoder omits the model field and
      # addresses the voice with `voice_id`, defaulting to `eve`.
      TTS_1 = "tts-1"
    end
  end
end
