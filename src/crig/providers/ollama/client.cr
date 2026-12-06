module Crig::Providers::Ollama
  # A daemon configuration bound to the native HTTP transport.
  struct Client
    getter config : OllamaConfig

    def initialize(@config : OllamaConfig = OllamaConfig.new)
    end

    def self.from_config(config : OllamaConfig) : self
      new(config)
    end

    def self.builder : ClientBuilder
      ClientBuilder.new
    end

    def self.from_env : self
      new(OllamaConfig.from_env)
    end

    def base_url : String
      @config.base_url
    end

    def completion(model : String)
      Crig::Driver::Model.new(@config.completion(model), transport)
    end

    def native_completion(model : String)
      Crig::Driver::Model.new(@config.native_completion(model), transport)
    end

    def completion_model(model : String) : CompletionModel
      CompletionModel.new(self, model, @config.completion(model))
    end

    def native_completion_model(model : String)
      ChatModel.new(self, model, @config.native_completion(model))
    end

    def embedding_model(model : String, ndims : Int32? = nil) : EmbeddingModel
      EmbeddingModel.new(self, model, ndims || Ollama.model_dimensions_from_identifier(model) || 0)
    end

    # The embedding model for `model`, as the wire bound to this daemon's
    # transport (upstream `Ollama::embedding`). `ndims` is the width the wire
    # reports, defaulting to the model's published width.
    def embedding(model : String, ndims : Int32? = nil)
      Crig::Driver::Model.new(@config.embedding(model, ndims), transport)
    end

    # The models the daemon serves (upstream `Ollama::list_models`), through
    # `GET /api/tags`'s own wire.
    def list_models : Crig::ModelList
      Crig::Driver::Model.new(@config.models, transport).list
    end

    def embedding_model_with_ndims(model : String, ndims : Int32) : EmbeddingModel
      embedding_model(model, ndims)
    end

    def post_json(path : String, body : String) : HTTP::Client::Response
      request = @config.request("POST", path)
      HTTP::Client.exec("POST", request.resource, headers: request.headers, body: body)
    end

    def build_uri(path : String) : String
      "#{base_url.rstrip('/')}/#{path.lstrip('/')}"
    end

    private def transport
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(base_url)))
    end
  end
end
