require "../openai/config"
require "../openai/wire/image_wire"
require "../openai/wire/speech_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"
require "./audio_generation"
require "./image_generation"

module Crig
  module Providers
    module XAI
      struct Client
        include Crig::ImageGenerationClient(Crig::Providers::XAI::ImageGenerationModel)
        include Crig::AudioGenerationClient(Crig::Providers::XAI::AudioGenerationModel)

        # The configuration the media wires this client builds come from
        # (upstream `OpenAIConfig` on the XAI dialect): the credential, the base
        # URL and the dialect's policy, which is what makes the requests xAI's.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::XAI,
            @api_key.token,
          ).with_base_url(@base_url)
        end

        # The image model on the XAI dialect's wire (upstream
        # `client::OpenAI::image_generation`, which every `openai_vendor!`
        # provider shares): `aspect_ratio` rather than `size`, and a base64
        # reply.
        def image_generation(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(
            config.image_generation(model),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end

        # The speech model on the dialect's speech wire (upstream
        # `client::OpenAI::audio_generation`): `/v1/tts`, which takes no model
        # and defaults the voice to `eve`.
        def audio_generation(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Speech, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(
            config.audio_generation(model),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end
      end
    end
  end
end
