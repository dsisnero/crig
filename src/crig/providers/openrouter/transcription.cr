module Crig
  module Providers
    module OpenRouter
      WHISPER_1              = "openai/whisper-1"
      WHISPER_LARGE_V3_TURBO = "openai/whisper-large-v3-turbo"
      WHISPER_LARGE_V3       = "openai/whisper-large-v3"
      GPT_4O_TRANSCRIBE      = "openai/gpt-4o-transcribe"
      GPT_4O_MINI_TRANSCRIBE = "openai/gpt-4o-mini-transcribe"
      CHIRP_3                = "google/chirp-3"
    end
  end
end

require "./transcription_model"
require "./client_media"
