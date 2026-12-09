require "http/client"
require "../../client/verify"

module Crig
  module Providers
    module OpenAI
      struct OpenAIResponsesExt
      end

      struct OpenAIResponsesExtBuilder
      end

      struct OpenAICompletionsExt
      end

      struct OpenAICompletionsExtBuilder
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = OPENAI_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          api_key = @api_key || raise "OPENAI_API_KEY not set"
          Client.new(api_key, @base_url)
        end
      end

      struct CompletionsClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = OPENAI_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : CompletionsClient
          api_key = @api_key || raise "OPENAI_API_KEY not set"
          CompletionsClient.new(api_key, @base_url)
        end
      end

      struct ApiErrorResponse
        include JSON::Serializable

        getter message : String

        def initialize(@message : String)
        end
      end

      struct Client
        include Crig::Client::VerifyClient

        getter api_key : Crig::BearerAuth
        getter base_url : String
        getter system_instructions_placement : SystemInstructionsPlacement

        def initialize(
          @api_key : Crig::BearerAuth,
          @base_url : String = OPENAI_API_BASE_URL,
          @system_instructions_placement : SystemInstructionsPlacement = SystemInstructionsPlacement::Instructions,
        )
        end

        def self.new(api_key : String, base_url : String = OPENAI_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("OPENAI_API_KEY")
          base_url = Crig::Client.env_optional("OPENAI_BASE_URL") || OPENAI_API_BASE_URL
          new(api_key, base_url)
        end

        def self.from_val(input : Crig::BearerAuth) : self
          new(input, OPENAI_API_BASE_URL)
        end

        def completions_api : CompletionsClient
          CompletionsClient.new(@api_key, @base_url)
        end

        def responses_websocket_builder(model : String) : Crig::Providers::OpenAI::ResponsesWebSocketSessionBuilder
          Crig::Providers::OpenAI::ResponsesWebSocketSessionBuilder.new(completion_model(model))
        end

        def responses_websocket(model : String) : Crig::Providers::OpenAI::ResponsesWebSocketSession
          responses_websocket_builder(model).connect
        end

        # The embedding model for `model` (upstream `OpenAI::embedding`): the
        # shared embedding wire on this client's transport, `ndims` wide when set.
        def embedding(model : String, ndims : Int32? = nil)
          Crig::Driver::Model.new(
            config.embedding(model, ndims),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url))
            ),
          )
        end

        # This client as the dyn builder sees it: its pinned door, erased.
        include Crig::Client::EmbeddingsClientDyn

        def erased_embedding(model : String, ndims : Int32? = nil) : Crig::Client::ErasedEmbeddingModel
          embedding(model, ndims).erase
        end

        # The configuration this client states (upstream `OpenAIConfig` on the
        # OPENAI dialect): the credential, the base URL, and where Rig's system
        # instructions go. A wire the client builds reads its provider facts
        # from here, as the dialect-based clients do with their own configs.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig
            .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, @api_key.token)
            .with_base_url(@base_url)
            .with_system_instructions_placement(@system_instructions_placement)
        end

        # Check that the provider accepts the configured credential (upstream
        # `Client::verify`): the verify wire sends the dialect's empty check
        # request and the reply's status is the answer. A 401 or 403 is the
        # credential's verdict (`ProviderError::InvalidAuthentication`),
        # keeping the reply; every other failure is the provider failure it is.
        def verify : Nil
          Crig::Driver::Model.new(
            config.verify,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url))
            ),
          ).verify
        end

        def post_json(path : String, body : String, headers : Hash(String, String) = {} of String => String) : HTTP::Client::Response
          all_headers = HTTP::Headers{
            "Authorization" => "Bearer #{@api_key.token}",
            "Content-Type"  => "application/json",
            "Accept"        => "application/json",
          }
          headers.each { |key, value| all_headers[key] = value }
          HTTP::Client.exec("POST", build_uri(path), headers: all_headers, body: body)
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end

      struct CompletionsClient
        getter api_key : Crig::BearerAuth
        getter base_url : String

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = OPENAI_API_BASE_URL)
        end

        def self.new(api_key : String, base_url : String = OPENAI_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : CompletionsClientBuilder
          CompletionsClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("OPENAI_API_KEY")
          base_url = Crig::Client.env_optional("OPENAI_BASE_URL") || OPENAI_API_BASE_URL
          new(api_key, base_url)
        end

        def self.from_val(input : Crig::BearerAuth) : self
          new(input, OPENAI_API_BASE_URL)
        end

        def completion_model(model : String) : Crig::Providers::OpenAI::CompletionModel
          Crig::Providers::OpenAI::CompletionModel.new(self, model)
        end

        # The configuration this client states (upstream `OpenAIConfig` on the
        # OPENAI dialect): the credential and the base URL. A wire the client
        # builds reads its provider facts from here, as the dialect-based
        # clients do with their own configs.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          @vendor_config || Crig::Providers::OpenAI::OpenAIConfig
            .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, @api_key.token)
            .with_base_url(@base_url)
        end

        def responses_api : Client
          Client.new(@api_key, @base_url, @system_instructions_placement)
        end

        def with_system_instructions_placement(placement : SystemInstructionsPlacement) : Client
          Client.new(@api_key, @base_url, placement)
        end

        def with_system_instructions_as_messages : Client
          with_system_instructions_placement(SystemInstructionsPlacement::InputSystemMessages)
        end

        def post_json(path : String, body : String, headers : Hash(String, String) = {} of String => String) : HTTP::Client::Response
          all_headers = HTTP::Headers{
            "Authorization" => "Bearer #{@api_key.token}",
            "Content-Type"  => "application/json",
            "Accept"        => "application/json",
          }
          headers.each { |key, value| all_headers[key] = value }
          HTTP::Client.exec("POST", build_uri(path), headers: all_headers, body: body)
        end

        private def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end
    end
  end
end

require "./completions_client"
