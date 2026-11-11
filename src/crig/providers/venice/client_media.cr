require "../openai/config"
require "../openai/wire/transcription_wire"
require "../openai/wire/image_wire"
require "../openai/wire/speech_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"
require "./transcription_model"

module Crig::Providers::Venice
  struct Client
    include Crig::TranscriptionClient(Crig::Providers::Venice::TranscriptionModel)

    # The configuration the media wires this client builds come from
    # (upstream `OpenAIConfig` on the VENICE dialect): the credential, the base
    # URL and the dialect's policy. The base already carries `/api/v1`, so the
    # dialect's routes are relative to it.
    def config : Crig::Providers::OpenAI::OpenAIConfig
      Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::VENICE,
        @api_key,
      ).with_base_url(@base_url)
    end

    # The transcription model on the VENICE dialect's wire (upstream
    # `client::OpenAI::transcription`, which every `openai_vendor!` provider
    # shares): the shared multipart body at `/audio/transcriptions`.
    def transcription(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
      Crig::Driver::Model.new(
        config.transcription(model),
        Crig::Driver::HttpTransport.new(
          Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
        ),
      )
    end

    # The image model on the dialect's image wire (upstream
    # `client::OpenAI::image_generation`): `/image/generate` with `width`/
    # `height`, answered by bare base64 payloads in `images`.
    def image_generation(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Images, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
      Crig::Driver::Model.new(
        config.image_generation(model),
        Crig::Driver::HttpTransport.new(
          Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
        ),
      )
    end

    # The speech model on the dialect's speech wire (upstream
    # `client::OpenAI::audio_generation`): the shared body at `/audio/speech`.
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
