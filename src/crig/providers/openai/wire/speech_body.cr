module Crig
  module Providers
    module OpenAI
      module Wire
        # Which body a speech endpoint takes (upstream `SpeechBody`): the body
        # names the reply shape too — OpenAI and xAI answer with the audio
        # itself, Hyperbolic wraps it base64-encoded in a JSON envelope.
        enum SpeechBody
          # OpenAI: `{model, input, voice, speed}`.
          OpenAi
          # xAI: `{text, voice_id, language}`, with `eve` as the default voice.
          Xai
          # Hyperbolic: `{language, speaker, text, speed}`, answered with
          # `{"audio": "<base64>"}` rather than the audio bytes themselves.
          #
          # It addresses this endpoint by *language*, so the identifier a
          # caller passes as the model is the language tag (`"EN"`).
          Hyperbolic
        end
      end
    end
  end
end
