require "http/client"
require "../../client/verify"

module Crig
  module Providers
    module Anthropic
      ANTHROPIC_API_BASE_URL   = "https://api.anthropic.com"
      ANTHROPIC_VERSION_LATEST = "2023-06-01"

      struct AnthropicExt
      end

      struct AnthropicBuilder
        getter anthropic_version : String
        getter anthropic_betas : Array(String)

        def initialize(
          @anthropic_version : String = ANTHROPIC_VERSION_LATEST,
          @anthropic_betas : Array(String) = [] of String,
        )
        end
      end

      # Anthropic's credential. It is a `Wire::Secret`, so no rendering of the
      # key — or of a client holding one — states it; `token` is the one way to
      # reach the value, and only the header that sends it does.
      struct AnthropicKey
        getter secret : Crig::Wire::Secret

        def initialize(@secret : Crig::Wire::Secret)
        end

        def self.new(token : String) : self
          new(Crig::Wire::Secret.from(token))
        end

        # The credential itself, for the request that sends it.
        def token : String
          @secret.expose
        end

        def to_header : Tuple(String, String)
          {"x-api-key", token}
        end
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String
        getter anthropic_version : String
        getter anthropic_betas : Array(String)
        getter http_client : (HTTP::Client | Client::WrappedTransport)?

        def initialize(
          @api_key : String? = nil,
          @base_url : String = ANTHROPIC_API_BASE_URL,
          @anthropic_version : String = ANTHROPIC_VERSION_LATEST,
          @anthropic_betas : Array(String) = [] of String,
          @http_client : (HTTP::Client | Client::WrappedTransport)? = nil,
        )
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url, @anthropic_version, @anthropic_betas.dup, @http_client)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url, @anthropic_version, @anthropic_betas.dup, @http_client)
        end

        def anthropic_version(anthropic_version : String) : self
          self.class.new(@api_key, @base_url, anthropic_version, @anthropic_betas.dup, @http_client)
        end

        def anthropic_betas(anthropic_betas : Enumerable(String)) : self
          self.class.new(@api_key, @base_url, @anthropic_version, anthropic_betas.to_a, @http_client)
        end

        def anthropic_beta(anthropic_beta : String) : self
          updated_betas = @anthropic_betas.dup
          updated_betas << anthropic_beta
          self.class.new(@api_key, @base_url, @anthropic_version, updated_betas, @http_client)
        end

        def http_client(http_client : HTTP::Client) : self
          self.class.new(@api_key, @base_url, @anthropic_version, @anthropic_betas.dup, http_client)
        end

        def http_client(http_client : Crig::HttpClient::HttpClientExt) : self
          self.class.new(@api_key, @base_url, @anthropic_version, @anthropic_betas.dup, Client::WrappedTransport.wrap(http_client))
        end

        def build : Client
          api_key = @api_key || raise "ANTHROPIC_API_KEY not set"
          Client.new(api_key, @base_url, @anthropic_version, @anthropic_betas, @http_client)
        end
      end

      struct Client
        include Crig::Client::VerifyClient

        class WrappedTransport
          def initialize(
            @send_proc : Proc(HTTP::Request, Bytes, Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)),
            @send_multipart_proc : Proc(HTTP::Request, Crig::HttpClient::MultipartForm, Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)),
            @send_streaming_proc : Proc(HTTP::Request, Bytes, Crig::HttpClient::Result(Crig::HttpClient::StreamingResponse, Crig::HttpClient::Error)),
          )
          end

          def self.wrap(http_client : H) forall H
            new(
              ->(req : HTTP::Request, body : Bytes) { http_client.send(req, body) },
              ->(req : HTTP::Request, form : Crig::HttpClient::MultipartForm) { http_client.send_multipart(req, form) },
              ->(req : HTTP::Request, body : Bytes) { http_client.send_streaming(req, body) },
            )
          end

          def send(req : HTTP::Request, body : Bytes = Bytes.empty) : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
            @send_proc.call(req, body)
          end

          def send_multipart(req : HTTP::Request, form : Crig::HttpClient::MultipartForm) : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
            @send_multipart_proc.call(req, form)
          end

          def send_streaming(req : HTTP::Request, body : Bytes = Bytes.empty) : Crig::HttpClient::Result(Crig::HttpClient::StreamingResponse, Crig::HttpClient::Error)
            @send_streaming_proc.call(req, body)
          end
        end

        struct TransportResponse
          getter status_code : Int32
          getter body : String
          getter headers : HTTP::Headers

          def initialize(@status_code : Int32, @body : String, @headers : HTTP::Headers = HTTP::Headers.new)
          end
        end

        getter api_key : AnthropicKey
        getter base_url : String
        getter anthropic_version : String
        getter anthropic_betas : Array(String)
        getter http_client : (HTTP::Client | WrappedTransport)?

        def initialize(
          @api_key : AnthropicKey,
          @base_url : String = ANTHROPIC_API_BASE_URL,
          @anthropic_version : String = ANTHROPIC_VERSION_LATEST,
          @anthropic_betas : Array(String) = [] of String,
          @http_client : (HTTP::Client | WrappedTransport)? = nil,
        )
        end

        def self.new(
          api_key : String,
          base_url : String = ANTHROPIC_API_BASE_URL,
          anthropic_version : String = ANTHROPIC_VERSION_LATEST,
          anthropic_betas : Array(String) = [] of String,
          http_client : (HTTP::Client | WrappedTransport)? = nil,
        ) : self
          new(AnthropicKey.new(api_key), base_url, anthropic_version, anthropic_betas, http_client)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("ANTHROPIC_API_KEY")
          builder.api_key(api_key).build
        end

        def self.from_val(input : String) : self
          builder.api_key(input).build
        end

        # The configuration this client states (upstream `AnthropicConfig`): the
        # credential, the API root, the version, the betas and the registered
        # Anthropic dialect. It is data a host may store, and the credential is
        # never written out.
        def config : AnthropicConfig
          AnthropicConfig.new(
            @api_key.secret,
            @base_url,
            @anthropic_version,
            @anthropic_betas.dup,
            Wire::Dialects::ANTHROPIC,
          )
        end

        # A client from a stored configuration. A reloaded configuration carries
        # no credential, so the client sends none until one is supplied again.
        def self.from_config(config : AnthropicConfig) : self
          new(AnthropicKey.new(config.api_key), config.base_url, config.version, config.betas.dup)
        end

        # The request headers every Messages-format endpoint takes (upstream
        # `AnthropicConfig::headers`): the credential, the API version, and the
        # betas when any were configured.
        def messages_headers : HTTP::Headers
          headers = HTTP::Headers{
            "x-api-key"         => @api_key.token,
            "anthropic-version" => @anthropic_version,
          }
          unless @anthropic_betas.empty?
            headers["anthropic-beta"] = @anthropic_betas.join(",")
          end
          headers
        end

        # The Messages headers plus the JSON content negotiation the POST
        # endpoints send.
        def default_headers : HTTP::Headers
          headers = messages_headers
          headers["content-type"] = "application/json"
          headers["accept"] = "application/json"
          headers
        end

        def post_json(path : String, body : String, headers : Hash(String, String) = {} of String => String) : TransportResponse
          all_headers = default_headers
          headers.each { |key, value| all_headers[key] = value }

          if http_client = @http_client
            case http_client
            when WrappedTransport
              request = HTTP::Request.new("POST", build_uri(path), all_headers, body)
              response = http_client.send(request, body.to_slice).unwrap
              response_body = Crig::HttpClient.decode_text(response.body.receive.unwrap)
              return TransportResponse.new(response.status_code, response_body, response.headers)
            end
          end

          response = HTTP::Client.exec("POST", build_uri(path), headers: all_headers, body: body)
          TransportResponse.new(response.status_code, response.body, response.headers)
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end

        # Check that the provider accepts the configured credential (upstream
        # `Client::verify`): the verify wire `GET`s the Messages model list and
        # the reply's status is the answer. A 401 or 403 is the credential's
        # verdict (`ProviderError::InvalidAuthentication`), keeping the reply;
        # every other failure is the provider failure it is.
        def verify : Nil
          Crig::Driver::Model.new(
            Wire::Verify.for_client(self),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url))
            ),
          ).verify
        end
      end

      def self.normalize_anthropic_base_url(base_url : String) : String
        trimmed = base_url.rstrip('/')
        if trimmed.ends_with?("/v1/messages")
          trimmed[0...-"/v1/messages".size]
        elsif trimmed.ends_with?("/messages")
          trimmed[0...-"/messages".size]
        elsif trimmed.ends_with?("/v1")
          trimmed[0...-"/v1".size]
        else
          trimmed
        end
      end
    end
  end
end
