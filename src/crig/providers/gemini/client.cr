require "http/client"
require "../../wire/secret"

module Crig
  module Providers
    module Gemini
      GEMINI_API_BASE_URL = "https://generativelanguage.googleapis.com"

      # Gemini's credential. It is a `Wire::Secret`, so no rendering of the key —
      # or of the client, its ext or its builder — states it; `api_key` (on the
      # exts) and `value` (here) are the accessors that reach it, and only the
      # query and header that send it do.
      struct GeminiExt
        getter secret : Crig::Wire::Secret

        def initialize(secret : String | Crig::Wire::Secret)
          @secret = secret.is_a?(Crig::Wire::Secret) ? secret : Crig::Wire::Secret.from(secret)
        end

        # The credential itself, for the `?key=` query that sends it.
        def api_key : String
          @secret.expose
        end
      end

      struct GeminiBuilder
      end

      struct GeminiInteractionsExt
        getter secret : Crig::Wire::Secret

        def initialize(secret : String | Crig::Wire::Secret)
          @secret = secret.is_a?(Crig::Wire::Secret) ? secret : Crig::Wire::Secret.from(secret)
        end

        # The credential itself, for the `x-goog-api-key` header that sends it.
        def api_key : String
          @secret.expose
        end
      end

      struct GeminiInteractionsBuilder
      end

      struct GeminiApiKey
        getter secret : Crig::Wire::Secret

        def initialize(secret : String | Crig::Wire::Secret)
          @secret = secret.is_a?(Crig::Wire::Secret) ? secret : Crig::Wire::Secret.from(secret)
        end

        def self.from(value : String | Crig::Wire::Secret) : self
          new(value)
        end

        # The credential itself.
        def value : String
          @secret.expose
        end
      end

      struct ClientBuilder
        getter api_key : GeminiApiKey?
        getter base_url : String

        def initialize(@api_key : GeminiApiKey? = nil, @base_url : String = GEMINI_API_BASE_URL)
        end

        def api_key(value : String | GeminiApiKey) : self
          api_key = value.is_a?(GeminiApiKey) ? value : GeminiApiKey.new(value)
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          api_key = @api_key || raise "GEMINI_API_KEY not set"
          Client.new(api_key.secret, @base_url)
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

      struct Client
        include Crig::Client::VerifyClient

        getter ext : GeminiExt
        getter base_url : String

        def initialize(api_key : String | Crig::Wire::Secret, @base_url : String = GEMINI_API_BASE_URL)
          @ext = GeminiExt.new(api_key)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = ENV["GEMINI_API_KEY"]? || raise "GEMINI_API_KEY not set"
          new(api_key)
        end

        def self.from_val(input : GeminiApiKey) : self
          new(input.secret)
        end

        # A client from a stored configuration: a reloaded configuration carries
        # no credential, so the client sends none until one is supplied again.
        def self.from_config(config : GeminiConfig) : self
          new(config.api_key, config.base_url)
        end

        # The configuration this client states (upstream `GeminiConfig`): the
        # credential and the API root its routes are built from. It is data a
        # host may store, and the credential is never written out.
        def config : GeminiConfig
          GeminiConfig.new(@ext.secret, @base_url)
        end

        # Check that the provider accepts the configured key (upstream
        # `Client::verify`): the verify wire `GET`s the model list with the
        # `?key=` query the rest of the provider uses, and the reply's status is
        # the answer. A 401 or 403 is the credential's verdict
        # (`ProviderError::InvalidAuthentication`) keeping the reply; every
        # other failure is the provider failure it is.
        def verify : Nil
          Crig::Driver::Model.new(
            Wire::VerifyKey.for_client(self),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url))
            ),
          ).verify
        end

        def build_uri(path : String, sse : Bool = false) : String
          separator = path.includes?("?") ? "&" : "?"
          suffix = sse ? "&alt=sse" : ""
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}#{separator}key=#{@ext.api_key}#{suffix}"
        end

        def post_json(path : String, body : String, sse : Bool = false) : HTTP::Client::Response
          headers = HTTP::Headers{
            "Content-Type" => "application/json",
            "Accept"       => sse ? "text/event-stream" : "application/json",
          }
          HTTP::Client.exec("POST", build_uri(path, sse), headers: headers, body: body)
        end

        def get(path : String, sse : Bool = false) : HTTP::Client::Response
          headers = HTTP::Headers{"Accept" => sse ? "text/event-stream" : "application/json"}
          HTTP::Client.get(build_uri(path, sse), headers: headers)
        end

        def patch_json(path : String, body : String) : HTTP::Client::Response
          headers = HTTP::Headers{
            "Content-Type" => "application/json",
            "Accept"       => "application/json",
          }
          HTTP::Client.exec("PATCH", build_uri(path), headers: headers, body: body)
        end

        def delete(path : String) : HTTP::Client::Response
          HTTP::Client.exec("DELETE", build_uri(path))
        end

        def interactions_api : InteractionsClient
          InteractionsClient.new(@ext.secret, @base_url)
        end

        def completion_model(model : String) : Crig::Providers::Gemini::CompletionModel
          Crig::Providers::Gemini::CompletionModel.new(self, model)
        end

        # The `generateContent` completion wire for `model`, bound to a
        # transport rooted at this client's API root (upstream
        # `Client::completion`): the v0.43 door, through which a caller drives
        # the wire directly. `completion_model` stays the completion-client
        # door the port's trait-based surface uses.
        def completion(model : String) : Crig::Driver::Model(Wire::GenerateContent, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(
            config.completion(model),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url))
            ),
          )
        end
      end

      struct InteractionsClient
        getter ext : GeminiInteractionsExt
        getter base_url : String

        def initialize(api_key : String | Crig::Wire::Secret, @base_url : String = GEMINI_API_BASE_URL)
          @ext = GeminiInteractionsExt.new(api_key)
        end

        def self.from_env : self
          api_key = ENV["GEMINI_API_KEY"]? || raise "GEMINI_API_KEY not set"
          new(api_key)
        end

        def self.from_val(input : GeminiApiKey) : self
          new(input.secret)
        end

        def build_uri(path : String, sse : Bool = false) : String
          trimmed = path.lstrip('/')
          if sse
            separator = trimmed.includes?('?') ? "&" : "?"
            "#{@base_url.rstrip('/')}/#{trimmed}#{separator}alt=sse"
          else
            "#{@base_url.rstrip('/')}/#{trimmed}"
          end
        end

        def post_json(path : String, body : String, sse : Bool = false) : HTTP::Client::Response
          headers = HTTP::Headers{
            "x-goog-api-key" => @ext.api_key,
            "Content-Type"   => "application/json",
            "Accept"         => sse ? "text/event-stream" : "application/json",
          }
          HTTP::Client.exec("POST", build_uri(path, sse), headers: headers, body: body)
        end

        def get(path : String, sse : Bool = false) : HTTP::Client::Response
          headers = HTTP::Headers{
            "x-goog-api-key" => @ext.api_key,
            "Accept"         => sse ? "text/event-stream" : "application/json",
          }
          HTTP::Client.get(build_uri(path, sse), headers: headers)
        end

        def generate_content_api : Client
          Client.new(@ext.secret, @base_url)
        end

        def completion_model(model : String) : Crig::Providers::Gemini::Interactions::InteractionsCompletionModel
          Crig::Providers::Gemini::Interactions::InteractionsCompletionModel.new(self, model)
        end

        def create_interaction(request : Crig::Providers::Gemini::Interactions::CreateInteractionRequest) : Crig::Providers::Gemini::Interactions::Interaction
          raise Crig::ProviderError.request("stream=true requires stream_interaction_events") if request.stream == true
          response = post_json("/v1beta/interactions", request.to_json)
          if response.status_code >= 400
            raise Crig::ProviderError.from_http_response(response.status_code, response.body)
              .with_response_headers(response.headers)
          end
          Crig::Providers::Gemini::Interactions::Interaction.from_json(response.body)
        end

        def get_interaction(interaction_id : String) : Crig::Providers::Gemini::Interactions::Interaction
          response = get("/v1beta/interactions/#{interaction_id}")
          if response.status_code >= 400
            raise Crig::ProviderError.from_http_response(response.status_code, response.body)
              .with_response_headers(response.headers)
          end
          Crig::Providers::Gemini::Interactions::Interaction.from_json(response.body)
        end

        def stream_interaction_events(request : Crig::Providers::Gemini::Interactions::CreateInteractionRequest) : Crig::Providers::Gemini::Interactions::Streaming::InteractionEventStream
          response = post_json("/v1beta/interactions", request.to_json, sse: true)
          if response.status_code >= 400
            raise Crig::ProviderError.from_http_response(response.status_code, response.body)
              .with_response_headers(response.headers)
          end
          Crig::Providers::Gemini::Interactions::Streaming.parse_event_stream(response.body)
        end

        def stream_interaction_events_by_id(interaction_id : String, last_event_id : String? = nil) : Crig::Providers::Gemini::Interactions::Streaming::InteractionEventStream
          response = get(Crig::Providers::Gemini::Interactions.build_interaction_stream_path(interaction_id, last_event_id), sse: true)
          if response.status_code >= 400
            raise Crig::ProviderError.from_http_response(response.status_code, response.body)
              .with_response_headers(response.headers)
          end
          Crig::Providers::Gemini::Interactions::Streaming.parse_event_stream(response.body)
        end
      end
    end
  end
end
