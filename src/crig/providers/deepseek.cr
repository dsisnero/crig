require "./deepseek/completion_model"
require "../wire/secret"

module Crig
  module Providers
    module DeepSeek
      DEEPSEEK_API_BASE_URL = "https://api.deepseek.com"
      DEEPSEEK_CHAT         = "deepseek-chat"
      DEEPSEEK_REASONER     = "deepseek-reasoner"

      # The unversioned name DeepSeek points at its latest Flash model, which is
      # DeepSeek-V4.1-Flash as of September 2026 (upstream #2704).
      DEEPSEEK_FLASH    = "deepseek-flash"
      DEEPSEEK_V4_FLASH = "deepseek-v4-flash"
      DEEPSEEK_V4_PRO   = "deepseek-v4-pro"

      # The provider name its wire reports (upstream
      # `providers/deepseek.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "deepseek"

      struct ClientBuilder
        getter api_key : Crig::Wire::Secret?
        getter base_url : String

        def initialize(@api_key : Crig::Wire::Secret? = nil, @base_url : String = DEEPSEEK_API_BASE_URL)
        end

        def api_key(api_key : String | Crig::Wire::Secret) : self
          key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          self.class.new(key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          api_key = @api_key || raise "DEEPSEEK_API_KEY not set"
          Client.new(api_key, @base_url)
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
          if message = value["message"]?.try(&.as_s?)
            new(error: ApiErrorResponse.new(message))
          else
            new(ok: yield value)
          end
        end
      end

      # DeepSeek's client. The credential is a `Wire::Secret`, so no rendering of
      # the client states it; `api_key` is the one accessor that reaches the
      # value, and only the header that sends it does.
      struct Client
        getter secret : Crig::Wire::Secret
        getter base_url : String

        def initialize(secret : String | Crig::Wire::Secret, @base_url : String = DEEPSEEK_API_BASE_URL)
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
          api_key = Crig::Client.env_required("DEEPSEEK_API_KEY")
          new(api_key)
        end

        def self.from_val(input : String) : self
          new(input)
        end

        def default_headers(accept : String = "application/json") : HTTP::Headers
          HTTP::Headers{
            "Authorization" => "Bearer #{api_key}",
            "Content-Type"  => "application/json",
            "Accept"        => accept,
          }
        end

        def post_json(path : String, body : String, accept : String = "application/json") : HTTP::Client::Response
          HTTP::Client.exec("POST", build_uri(path), headers: default_headers(accept), body: body)
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end
      end

      struct DeepSeekModelLister
        include Crig::Client::ModelLister(Crig::Providers::DeepSeek::Client)

        getter client : Crig::Providers::DeepSeek::Client

        def initialize(@client : Crig::Providers::DeepSeek::Client)
        end

        def list_all : Crig::ModelList
          path = "/models"
          uri = "#{@client.base_url.rstrip('/')}/#{path.lstrip('/')}"
          headers = HTTP::Headers{
            "Authorization" => "Bearer #{@client.api_key}",
            "Accept"        => "application/json",
          }
          response = HTTP::Client.get(uri, headers: headers)
          raise Crig::ModelListingError.api_error(response.status_code, response.body) unless response.success?

          parsed = JSON.parse(response.body)
          entries = parsed["data"].as_a.map do |entry|
            Crig::Model::Model.new(
              entry["id"].as_s,
              owned_by: entry["owned_by"]?.try(&.as_s),
            )
          end

          Crig::ModelList.new(entries)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::DeepSeek::CompletionModel)
      end
    end
  end
end
