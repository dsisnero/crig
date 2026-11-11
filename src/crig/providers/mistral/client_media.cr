require "../openai/config"
require "../openai/wire/transcription_wire"
require "../../driver/model"
require "../../driver/http_transport"
require "../../http_client/native"

module Crig
  module Providers
    module Mistral
      struct Client
        # The configuration the media wires this client builds come from
        # (upstream `OpenAIConfig` on the MISTRAL dialect): the credential,
        # the base URL and the dialect's policy.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::MISTRAL,
            @api_key.token,
          ).with_base_url(@base_url)
        end

        # The transcription model on the MISTRAL dialect's wire (upstream
        # `client::OpenAI::transcription`, which every `openai_vendor!`
        # provider shares): a multipart upload to its own `/v1` route.
        def transcription(model : String) : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Transcriptions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(
            config.transcription(model),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end
      end
    end
  end
end
