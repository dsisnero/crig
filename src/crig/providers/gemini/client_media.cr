require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"
require "./client"
require "./wire/transcriptions"
require "./wire/images"

module Crig
  module Providers
    module Gemini
      struct Client
        # The transcription model on Gemini's own wire (upstream
        # `Client::transcription`): `generateContent` with the audio inline.
        def transcription(model : String) : Crig::Driver::Model(Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(Wire::Transcriptions.new(config, model))
        end

        # The image-generation model on Gemini's own wire (upstream
        # `Client::image_generation`): `generateContent` asked for image output.
        def image_generation(model : String) : Crig::Driver::Model(Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(Wire::Images.new(config, model))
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
