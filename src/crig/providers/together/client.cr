require "http/client"

module Crig
  module Providers
    module Together
      # The client builder (upstream `openai_vendor!`'s `new`/`from_env`): the
      # credential and the base URL, then the client.
      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = TOGETHER_AI_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          api_key = @api_key || raise "TOGETHER_API_KEY not set"
          Client.new(api_key, @base_url)
        end
      end

      # Together AI: its `TOGETHER` dialect configuration on the shared OpenAI
      # client (upstream `openai_vendor!(openai::wire::TOGETHER, "Together AI")`).
      # Every model it builds sends through the OpenAI-compatible wire; the
      # provider-specific request rules live in the dialect's quirks.
      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String
        @inner : Crig::Providers::OpenAI::CompletionsClient

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = TOGETHER_AI_BASE_URL)
          @inner = Crig::Providers::OpenAI::CompletionsClient.new(config)
        end

        def self.new(api_key : String, base_url : String = TOGETHER_AI_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("TOGETHER_API_KEY")
          new(api_key)
        end

        def self.from_val(input : String) : self
          new(input)
        end

        # The configuration every wire this client builds comes from (upstream
        # `OpenAIConfig`): the Together dialect, the credential and the base URL
        # the client holds. It is data a host may store, and the credential is
        # never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::TOGETHER,
            @api_key.token,
          ).with_base_url(@base_url)
        end

        # The chat-completions model for `model` on the dialect's wire (upstream
        # `OpenAI::chat`).
        def chat(model : String)
          @inner.chat(model)
        end

        # The legacy completions model for `model` (upstream
        # `OpenAI::completion`).
        def completion(model : String)
          @inner.completion(model)
        end

        # The embedding model for `model` (upstream `OpenAI::embedding`).
        def embedding(model : String, ndims : Int32? = nil)
          @inner.embedding(model, ndims)
        end

        # The models Together AI serves (upstream `OpenAI::list_models`).
        def list_models : Crig::ModelList
          @inner.list_models
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        def embedding_model(model : String, ndims : Int32? = nil) : EmbeddingModel
          EmbeddingModel.new(self, model, ndims || 0)
        end

        def embedding_model_with_ndims(model : String, ndims : Int32) : EmbeddingModel
          EmbeddingModel.new(self, model, ndims)
        end
      end
    end
  end
end
