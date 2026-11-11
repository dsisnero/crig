require "../openai/config"
require "../openai/wire/transcription_wire"
require "../openai/wire/speech_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"
require "./transcription_model"
require "./audio_generation_model"

module Crig
  module Providers
    module OpenRouter
      struct Client
        include Crig::TranscriptionClient(Crig::Providers::OpenRouter::TranscriptionModel)
        include Crig::AudioGenerationClient(Crig::Providers::OpenRouter::AudioGenerationModel)

        # The gateway's transcription model on the OPENROUTER dialect's wire
        # (upstream `client::OpenAI::transcription`, which every
        # `openai_vendor!` provider shares). Its speech-to-text route takes
        # the audio base64 in a JSON body rather than a multipart upload.
        def transcription(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.transcription(model))
        end

        # The gateway's speech model on the dialect's speech wire (upstream
        # `client::OpenAI::audio_generation`).
        def audio_generation(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Speech, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.audio_generation(model))
        end

        # Compatibility entry point for the existing transcription builder.
        def transcription_model(model : String) : Crig::Providers::OpenRouter::TranscriptionModel
          Crig::Providers::OpenRouter::TranscriptionModel.make(self, model)
        end

        # Compatibility entry point for the existing speech builder.
        def audio_generation_model(model : String) : Crig::Providers::OpenRouter::AudioGenerationModel
          Crig::Providers::OpenRouter::AudioGenerationModel.make(self, model)
        end

        # The wire's descriptor name and the caller's app identity: the media
        # wires take `with_headers` for exactly this envelope.
        private def media_model(wire : W) : Crig::Driver::Model(W, Crig::Driver::HttpTransport(Crig::HttpClient::Native)) forall W
          Crig::Driver::Model.new(
            wire.with_headers(identity_headers),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end
      end
    end
  end
end
