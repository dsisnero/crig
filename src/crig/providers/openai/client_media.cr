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
