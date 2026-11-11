require "../openai/config"
require "../openai/wire/image_wire"
require "../openai/wire/speech_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"
require "./image_generation_model"
require "./audio_generation_model"

module Crig
  module Providers
    module Hyperbolic
      struct Client
        include Crig::ImageGenerationClient(Crig::Providers::Hyperbolic::ImageGenerationModel)
        include Crig::AudioGenerationClient(Crig::Providers::Hyperbolic::AudioGenerationModel)

        # The configuration the media wires this client builds come from
        # (upstream `OpenAIConfig` on the HYPERBOLIC dialect): the credential,
        # the base URL and the dialect's policy. The bare host is correct here
        # because every route these wires take carries its own `/v1`.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC,
            @api_key.token,
          ).with_base_url(@base_url)
        end

        # The image model on the HYPERBOLIC dialect's wire (upstream
        # `client::OpenAI::image_generation`): `/v1/image/generation`, which
        # names the model with `model_name` and answers in an `images`
        # envelope.
        def image_generation(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(
            config.image_generation(model),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end

        # The speech model on the dialect's speech wire (upstream
        # `client::OpenAI::audio_generation`). This endpoint takes a *language*
        # where every other vendor takes a model id, so `model` here is the
        # language tag (`"EN"`) and the wire puts it in the body.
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
