module Crig::Providers::Venice
  struct Client
    include Crig::CompletionClient(Crig::Providers::OpenAI::CompletionModel)
    include Crig::Client::ModelListingClient

    getter api_key : String
    getter base_url : String

    def initialize(@api_key : String, @base_url : String = VENICE_API_BASE_URL)
    end

    def self.builder : ClientBuilder
      ClientBuilder.new
    end

    def self.from_env : self
      new((Crig::Client.env_required("VENICE_API_KEY")), Crig::Client.env_optional("VENICE_BASE_URL") || VENICE_API_BASE_URL)
    end

    def build_uri(path : String) : String
      "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
    end

    def completion_model(model : String) : Crig::Providers::OpenAI::CompletionModel
      Crig::Providers::OpenAI::CompletionModel.new(Crig::Providers::OpenAI::CompletionsClient.new(@api_key, @base_url), model)
    end

    # The embedding model for `model` (upstream `OpenAI::embedding`), on the
    # OpenAI-compatible route this client's base URL names.
    def embedding(model : String, ndims : Int32? = nil)
      Crig::Providers::OpenAI::Client.new(@api_key, @base_url).embedding(model, ndims)
    end

    # This client as the dyn builder sees it: its pinned door, erased.
    include Crig::Client::EmbeddingsClientDyn

    def erased_embedding(model : String, ndims : Int32? = nil) : Crig::Client::ErasedEmbeddingModel
      embedding(model, ndims).erase
    end

    def list_models : Crig::ModelList
      VeniceModelLister.new(self).list_all
    end
  end
end
