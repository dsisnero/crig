require "./client"
require "./wire/transcription_wire"
require "./wire/image_wire"
require "./wire/speech_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"

module Crig
  module Providers
    module OpenAI
      struct Client
        include Crig::TranscriptionClient(Crig::Providers::OpenAI::TranscriptionModel)
        include Crig::ImageGenerationClient(Crig::Providers::OpenAI::ImageGenerationModel)
        include Crig::AudioGenerationClient(Crig::Providers::OpenAI::AudioGenerationModel)

        # The transcription model bound to the configured HTTP transport
        # (upstream `client::OpenAI::transcription`).
        def transcription(model : String) : Crig::Driver::Model(Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.transcription(model))
        end

        # The image model on the dialect's image wire (upstream
        # `client::OpenAI::image_generation`).
        def image_generation(model : String) : Crig::Driver::Model(Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.image_generation(model))
        end

        # The speech model on the dialect's speech wire (upstream
        # `client::OpenAI::audio_generation`).
        def audio_generation(model : String) : Crig::Driver::Model(Wire::Speech, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.audio_generation(model))
        end

        # Compatibility entry point for the existing transcription builder.
        def transcription_model(model : String) : TranscriptionModel
          TranscriptionModel.new(self, model)
        end

        # Compatibility entry point for the existing image builder.
        def image_generation_model(model : String) : ImageGenerationModel
          ImageGenerationModel.new(self, model)
        end

        # Compatibility entry point for the existing speech builder.
        def audio_generation_model(model : String) : AudioGenerationModel
          AudioGenerationModel.new(self, model)
        end

        private def media_model(wire : W) : Crig::Driver::Model(W, Crig::Driver::HttpTransport(Crig::HttpClient::Native)) forall W
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end
      end
    end
  end
end
