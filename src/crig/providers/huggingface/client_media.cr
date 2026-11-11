require "../openai/config"
require "../openai/wire/transcription_wire"
require "../openai/wire/image_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"
require "./transcription"
require "./image_generation"

module Crig
  module Providers
    module HuggingFace
      struct Client
        include Crig::TranscriptionClient(Crig::Providers::HuggingFace::TranscriptionModel)
        include Crig::ImageGenerationClient(Crig::Providers::HuggingFace::ImageGenerationModel)

        # The configuration the media wires this client builds come from
        # (upstream `OpenAIConfig` on the HUGGINGFACE dialect): the credential,
        # the base URL, and the backend the router forwards to, which decides
        # whether the model-addressed routes are served at all.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE,
            @api_key.token,
          ).with_base_url(@base_url).with_sub_route(@subprovider)
        end

        # The transcription model on the HUGGINGFACE dialect's wire (upstream
        # `client::OpenAI::transcription`). `model_is_modality_path` addresses
        # the model as the endpoint's path, and only the router's own inference
        # backend serves it; the shared multipart body still carries the model
        # as a form field.
        def transcription(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.transcription(model))
        end

        # The image model on the dialect's image wire (upstream
        # `client::OpenAI::image_generation`): the same model-addressed route,
        # the router's own body, and the image bytes as the reply.
        def image_generation(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.image_generation(model))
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
