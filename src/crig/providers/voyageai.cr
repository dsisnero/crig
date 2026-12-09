require "http/client"
require "./voyageai/rerank_api_data"
require "./voyageai/rerank_api_usage"
require "./voyageai/rerank_api_response"
require "./voyageai/config"
require "./voyageai/wire/embeddings"
require "./voyageai/rerank_model"

module Crig
  module Providers
    module VoyageAI
      # The provider descriptor name (upstream `PROVIDER_NAME`), as records
      # and telemetry spell it.
      PROVIDER_NAME = "voyageai"

      VOYAGEAI_API_BASE_URL = "https://api.voyageai.com/v1"

      VOYAGE_3_LARGE   = "voyage-3-large"
      VOYAGE_3_5       = "voyage-3.5"
      VOYAGE_3_5_LITE  = "voyage.3-5.lite"
      VOYAGE_CODE_3    = "voyage-code-3"
      VOYAGE_FINANCE_2 = "voyage-finance-2"
      VOYAGE_LAW_2     = "voyage-law-2"
      VOYAGE_CODE_2    = "voyage-code-2"

      RERANK_2_5      = "rerank-2.5"
      RERANK_2_5_LITE = "rerank-2.5-lite"
      RERANK_2        = "rerank-2"
      RERANK_2_LITE   = "rerank-2-lite"
      RERANK_1        = "rerank-1"
      RERANK_LITE_1   = "rerank-lite-1"

      def self.model_dimensions_from_identifier(model_identifier : String) : Int32?
        case model_identifier
        when VOYAGE_CODE_2
          1536
        when VOYAGE_3_LARGE, VOYAGE_3_5, VOYAGE_3_5_LITE, VOYAGE_CODE_3, VOYAGE_FINANCE_2, VOYAGE_LAW_2
          1024
        end
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = VOYAGEAI_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          key = @api_key || raise "VOYAGE_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      # An embedding reply's usage (upstream `providers/voyageai.rs::Usage`):
      # Voyage reports one counter, and every token of an embedding is input, so
      # there is no separate prompt/output split to decode.
      struct Usage
        include JSON::Serializable

        getter total_tokens : Int32

        def initialize(@total_tokens : Int32)
        end
      end

      struct EmbeddingData
        include JSON::Serializable

        getter object : String
        getter embedding : Array(Float64)
        getter index : Int32

        def initialize(@object : String, @embedding : Array(Float64), @index : Int32)
        end
      end

      struct EmbeddingResponse
        include JSON::Serializable

        getter object : String
        getter data : Array(EmbeddingData)
        getter model : String
        getter usage : Usage

        def initialize(@object : String, @data : Array(EmbeddingData), @model : String, @usage : Usage)
        end
      end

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
          if message = value.as_h["message"]?.try(&.as_s?)
            new(error: ApiErrorResponse.new(message))
          else
            new(ok: yield value)
          end
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = VOYAGEAI_API_BASE_URL)
        end

        def self.new(api_key : String, base_url : String = VOYAGEAI_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("VOYAGE_API_KEY")
          new(api_key, VOYAGEAI_API_BASE_URL)
        end

        def self.from_val(input : String) : self
          new(input, VOYAGEAI_API_BASE_URL)
        end

        # The embedding model for `model` (upstream `VoyageAI::embedding`): the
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

        # The configuration this client states (upstream `VoyageAiConfig`): the
        # credential and the API root its wires are built from. It is data a
        # host may store, and the credential is never written out.
        def config : VoyageAiConfig
          VoyageAiConfig.new(@api_key.token, @base_url)
        end

        def post_json(path : String, body : String) : HTTP::Client::Response
          headers = HTTP::Headers{
            "Authorization" => "Bearer #{@api_key.token}",
            "Content-Type"  => "application/json",
            "Accept"        => "application/json",
          }
          HTTP::Client.exec("POST", build_uri(path), headers: headers, body: body)
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end
    end
  end
end
