module Crig
  module Providers
    module HuggingFace
      HUGGINGFACE_API_BASE_URL = "https://router.huggingface.co"

      # The backend the router forwards to. The port used to carry its own twin
      # vocabulary here; it is now the wire's `SubRoute` (upstream `wire::
      # SubRoute`, #2538), so the chat rewrite can qualify a model without the
      # provider pre-qualifying it. `SubProvider`/`SubProviderKind` stay as the
      # provider-side spellings of the same values.
      alias SubProviderKind = Crig::Providers::OpenAI::Wire::SubRoute::Kind
      alias SubProvider = Crig::Providers::OpenAI::Wire::SubRoute

      struct HuggingFaceExt
        getter subprovider : SubProvider

        def initialize(@subprovider : SubProvider = SubProvider.hf_inference)
        end
      end

      struct HuggingFaceBuilder
        getter subprovider : SubProvider

        def initialize(@subprovider : SubProvider = SubProvider.hf_inference)
        end
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String
        getter subprovider : SubProvider

        def initialize(
          @api_key : String? = nil,
          @base_url : String = HUGGINGFACE_API_BASE_URL,
          @subprovider : SubProvider = SubProvider.hf_inference,
        )
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url, @subprovider)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url, @subprovider)
        end

        def subprovider(subprovider : SubProvider) : self
          self.class.new(@api_key, @base_url, subprovider)
        end

        def build : Client
          key = @api_key || raise "HUGGINGFACE_API_KEY is not set"
          Client.new(key, @base_url, @subprovider)
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String
        # The backend the router forwards to, as the wire's `SubRoute`; the chat
        # half hands it to `ChatWire` and the modality halves gate on it.
        getter subprovider : SubProvider

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = HUGGINGFACE_API_BASE_URL, @subprovider : SubProvider = SubProvider.hf_inference)
        end

        def self.new(api_key : String, base_url : String = HUGGINGFACE_API_BASE_URL, subprovider : SubProvider = SubProvider.hf_inference) : self
          new(Crig::BearerAuth.new(api_key), base_url, subprovider)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = ENV["HUGGINGFACE_API_KEY"]? || raise "HUGGINGFACE_API_KEY is not set"
          new(api_key)
        end

        def self.from_val(input : String) : self
          new(input)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the router's dialect, the credential, the
        # router's base URL and the backend it forwards to, which the chat
        # rewrite qualifies the model for. It is data a host may store, and the
        # credential is never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::HUGGINGFACE,
            @api_key.token,
          ).with_base_url(@base_url)
            .with_sub_route(@subprovider)
        end
      end
    end
  end
end
