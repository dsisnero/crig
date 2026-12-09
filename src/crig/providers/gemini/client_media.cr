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
        # The embedding model for `model` (upstream `Gemini::embedding`): the
        # batch `embedContent` wire on this client's transport, `ndims` wide when
        # set.
        def embedding(model : String, ndims : Int32? = nil) : Crig::Driver::Model(Wire::Embeddings, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(Wire::Embeddings.new(config, model, ndims))
        end

        # This client as the dyn builder sees it: its pinned door, erased.
        include Crig::Client::EmbeddingsClientDyn

        def erased_embedding(model : String, ndims : Int32? = nil) : Crig::Client::ErasedEmbeddingModel
          embedding(model, ndims).erase
        end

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
