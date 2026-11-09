module Crig
  module Providers
    module OpenAI
      module Wire
        # Which body a transcription endpoint takes (upstream
        # `TranscriptionBody`): OpenAI's `multipart/form-data` upload, or
        # OpenRouter's JSON body whose audio rides base64-encoded under
        # `input_audio`.
        enum TranscriptionBody
          # OpenAI: a multipart upload with the audio as a file part beside
          # `model`, `language`, `prompt` and `temperature`.
          Multipart
          # OpenRouter: `{"input_audio": {"data": "…", "format": "mp3"},
          # "model": …}`. The gateway's speech-to-text route serves only this
          # shape, and has no top-level `prompt` field at all.
          InputAudioJson
        end
      end
    end
  end
end
