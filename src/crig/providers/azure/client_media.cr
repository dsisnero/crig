require "../openai/config"
require "../openai/wire/transcription_wire"
require "../openai/wire/image_wire"
require "../openai/wire/speech_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"

module Crig
  module Providers
    module Azure
      struct Client
        # Azure is an OpenAI client on the AZURE dialect upstream. Preserve
        # the legacy client's credential mode, endpoint and endpoint versions.
        def config : OpenAI::OpenAIConfig
          config = OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::AZURE, @auth.secret)
            .with_base_url(@endpoint)
            .with_api_version(@api_version)
          config = config.with_auth(OpenAI::Wire::Auth::Bearer) if @auth.kind.token?
          if version = @audio_api_version
            config = config.with_audio_api_version(version)
          end
          config
        end

        # The deployment's transcription model on the shared OpenAI wire.
        def transcription(model : String) : Crig::Driver::Model(OpenAI::Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.transcription(model))
        end

        # The deployment's image model on the shared OpenAI wire.
        def image_generation(model : String) : Crig::Driver::Model(OpenAI::Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.image_generation(model))
        end

        # The deployment's speech model, using its own API version when set.
        def audio_generation(model : String) : Crig::Driver::Model(OpenAI::Wire::Speech, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          media_model(config.audio_generation(model))
        end

        private def media_model(wire : W) : Crig::Driver::Model(W, Crig::Driver::HttpTransport(Crig::HttpClient::Native)) forall W
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@endpoint)),
            ),
          )
        end
      end
    end
  end
end
