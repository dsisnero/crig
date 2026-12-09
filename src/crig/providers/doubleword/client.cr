require "http/client"

module Crig
  module Providers
    module Doubleword
      DOUBLEWORD_API_BASE_URL = "https://api.doubleword.ai/v1"

      struct DoublewordExt
      end

      struct DoublewordExtBuilder
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = DOUBLEWORD_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          key = @api_key || raise "DOUBLEWORD_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = DOUBLEWORD_API_BASE_URL)
        end

        def self.new(api_key : String, base_url : String = DOUBLEWORD_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("DOUBLEWORD_API_KEY")
          base_url = Crig::Client.env_optional("DOUBLEWORD_BASE_URL") || DOUBLEWORD_API_BASE_URL
          new(api_key, base_url)
        end

        def self.from_val(input : String) : self
          new(input)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the Doubleword dialect, the credential and
        # the base URL the client holds. It is data a host may store, and the
        # credential is never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
            @api_key.token,
          ).with_base_url(@base_url)
        end

        # The embedding model for `model` (upstream `Doubleword::embedding`): the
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

        def post_json(path : String, body : String, accept : String = "application/json") : HTTP::Client::Response
          HTTP::Client.exec(
            "POST",
            build_uri(path),
            headers: HTTP::Headers{
              "Authorization" => "Bearer #{@api_key.token}",
              "Content-Type"  => "application/json",
              "Accept"        => accept,
            },
            body: body,
          )
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end
    end
  end
end
