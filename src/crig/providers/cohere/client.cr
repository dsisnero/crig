require "../../wire/secret"

module Crig
  module Providers
    module Cohere
      COHERE_API_BASE_URL = "https://api.cohere.ai"

      struct ApiErrorResponse
        include JSON::Serializable

        getter message : String

        def initialize(@message : String)
        end
      end

      struct ApiResponse(T)
        getter ok : T?
        getter error : ApiErrorResponse?

        def initialize(@ok : T? = nil, @error : ApiErrorResponse? = nil)
        end

        def self.from_json_value(value : JSON::Any, & : JSON::Any -> T) : self
          if message = value["message"]?.try(&.as_s?)
            new(error: ApiErrorResponse.new(message))
          else
            new(ok: yield value)
          end
        end
      end

      struct ClientBuilder
        getter api_key : Crig::Wire::Secret?
        getter base_url : String

        def initialize(
          @api_key : Crig::Wire::Secret? = nil,
          @base_url : String = COHERE_API_BASE_URL,
        )
        end

        def api_key(api_key : String | Crig::Wire::Secret) : self
          key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          self.class.new(key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          api_key = @api_key || raise "COHERE_API_KEY not set"
          Client.new(api_key, @base_url)
        end
      end

      # Cohere's client. The credential is a `Wire::Secret`, so no rendering of
      # the client states it; `api_key` is the one accessor that reaches the
      # value, and only the header that sends it does.
      struct Client
        getter secret : Crig::Wire::Secret
        getter base_url : String

        def initialize(secret : String | Crig::Wire::Secret, @base_url : String = COHERE_API_BASE_URL)
          @secret = secret.is_a?(Crig::Wire::Secret) ? secret : Crig::Wire::Secret.from(secret)
        end

        # The credential itself, for the header that sends it.
        def api_key : String
          @secret.expose
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("COHERE_API_KEY")
          new(api_key)
        end

        def self.from_val(input : String) : self
          new(input)
        end

        # A client from a stored configuration (upstream `CohereConfig::connect`
        # in spirit): a reloaded configuration carries no credential, so the
        # client sends none until one is supplied again.
        def self.from_config(config : CohereConfig) : self
          new(config.api_key, config.base_url)
        end

        # The configuration this client states (upstream `CohereConfig`): the
        # credential and the API root its routes are built from. It is data a
        # host may store, and the credential is never written out.
        def config : CohereConfig
          CohereConfig.new(@secret, @base_url)
        end

        def default_headers : HTTP::Headers
          HTTP::Headers{
            "authorization" => "Bearer #{api_key}",
            "content-type"  => "application/json",
            "accept"        => "application/json",
          }
        end

        def post_json(path : String, body : String) : HTTP::Client::Response
          HTTP::Client.exec("POST", build_uri(path), headers: default_headers, body: body)
        end

        def get(path : String) : HTTP::Client::Response
          HTTP::Client.get(build_uri(path), headers: default_headers)
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end

        def embedding_model(model : String, input_type : String)
          ndims = Cohere.model_dimensions_from_identifier(model) || 0
          EmbeddingModel.new(self, model, input_type, ndims)
        end

        # The text-embedding model for `model`, as the wire bound to this
        # client's transport (upstream `Cohere::embedding`). `ndims` is the
        # width the wire reports, defaulting to the model's published width.
        def embedding(model : String, ndims : Int32? = nil)
          Crig::Driver::Model.new(config.embedding(model, ndims), transport)
        end

        # The image-embedding model (upstream `Cohere::image_embedding`).
        # Cohere embeds images with one fixed model, so it names none.
        def image_embedding
          Crig::Driver::Model.new(config.image_embedding, transport)
        end

        def image_embedding_model : ImageEmbeddingModel
          ImageEmbeddingModel.new(self)
        end

        def embeddings(model : String, input_type : String) : Crig::Embeddings::EmptyEmbeddingsBuilder(EmbeddingModel)
          Crig::Embeddings::EmbeddingsBuilder.new(embedding_model(model, input_type))
        end

        def embeddings(type : D.class, model : String, input_type : String) : Crig::Embeddings::EmptyEmbeddingsBuilder(EmbeddingModel) forall D
          Crig::Embeddings::EmbeddingsBuilder.new(embedding_model(model, input_type))
        end

        def embedding_model_with_ndims(model : String, input_type : String, ndims : Int32)
          EmbeddingModel.new(self, model, input_type, ndims)
        end

        def embeddings_with_ndims(model : String, input_type : String, ndims : Int32) : Crig::Embeddings::EmptyEmbeddingsBuilder(EmbeddingModel)
          Crig::Embeddings::EmbeddingsBuilder.new(embedding_model_with_ndims(model, input_type, ndims))
        end

        def embeddings_with_ndims(type : D.class, model : String, input_type : String, ndims : Int32) : Crig::Embeddings::EmptyEmbeddingsBuilder(EmbeddingModel) forall D
          Crig::Embeddings::EmbeddingsBuilder.new(embedding_model_with_ndims(model, input_type, ndims))
        end

        def completion_model(model : String) : Crig::Providers::Cohere::CompletionModel
          CompletionModel.new(self, model)
        end

        # The chat wire for `model`, bound to a transport rooted at this
        # client's API root (upstream `Client::completion`): a caller drives the
        # wire directly, and `CompletionModel#stream` does.
        def completion(model : String) : Crig::Driver::Model(CohereChat, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(CohereChat.new(config, model), transport)
        end

        private def transport
          Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)))
        end
      end
    end
  end
end
