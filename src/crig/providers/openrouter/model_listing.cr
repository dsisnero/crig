require "http/client"

module Crig
  module Providers
    module OpenRouter
      # The catalogue, read through the v0.43 models wire (upstream
      # `providers/openai/wire/modality.rs` over the OPENROUTER dialect): the
      # catalogue is one page, so no cursor follows, and the client's app
      # identity travels as request headers.
      struct OpenRouterModelLister
        include Crig::Client::ModelLister(Crig::Providers::OpenRouter::Client)

        getter client : Crig::Providers::OpenRouter::Client

        def initialize(@client : Crig::Providers::OpenRouter::Client)
        end

        def list_all : Crig::ModelList
          wire_model.list
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Models,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            @client.config.models.with_headers(@client.identity_headers),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end
      end
    end
  end
end
