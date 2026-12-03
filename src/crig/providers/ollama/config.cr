require "http/client"
require "json"
require "../../wire/secret"

module Crig
  module Providers
    module Ollama
      # The environment variable overriding the daemon's address.
      OLLAMA_BASE_URL_ENV = "OLLAMA_API_BASE_URL"
      # The environment variable carrying the bearer token a proxied daemon
      # requires. A local daemon needs none.
      OLLAMA_API_KEY_ENV = "OLLAMA_API_KEY"

      # The settings of an Ollama daemon (upstream
      # `providers/ollama/wire.rs::OllamaConfig`, #2538): serializable, with the
      # credential never written out. Both the address and the credential are
      # optional — a local daemon answers without either.
      #
      # The fields a stored configuration may carry; an unknown one is an error
      # rather than a silently dropped setting (upstream
      # `deny_unknown_fields`).
      class OllamaConfig
        FIELDS = %w[base_url api_key]

        # The daemon's address, without a trailing slash.
        getter base_url : String
        # Bearer token for a secured daemon. Empty by default; no credential is
        # sent when empty.
        getter api_key : Crig::Wire::Secret

        def initialize(
          @base_url : String = OLLAMA_API_BASE_URL,
          api_key : String | Crig::Wire::Secret = Crig::Wire::Secret.new,
        )
          @base_url = @base_url.rstrip('/')
          @api_key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
        end

        # The daemon `OLLAMA_API_BASE_URL` names, with the token
        # `OLLAMA_API_KEY` carries. Both are optional: an unset address is the
        # local daemon and an unset key is no credential.
        def self.from_env : self
          config = new
          if base_url = Crig::Client.env_optional(OLLAMA_BASE_URL_ENV)
            config = config.with_base_url(base_url) unless base_url.empty?
          end
          if api_key = Crig::Client.env_optional(OLLAMA_API_KEY_ENV)
            config = config.with_api_key(api_key) unless api_key.empty?
          end
          config
        end

        # Point the wires at another daemon.
        def with_base_url(base_url : String) : self
          self.class.new(base_url, @api_key)
        end

        # Authenticate against a proxied daemon.
        def with_api_key(api_key : String | Crig::Wire::Secret) : self
          self.class.new(@base_url, api_key)
        end

        # The chat wire for `model` (upstream `OllamaConfig::completion`).
        def completion(model : String) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
          Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::OLLAMA, @api_key)
            .with_base_url("#{@base_url}/v1").chat(model)
        end

        # The native daemon protocol, with model options and NDJSON.
        def native_completion(model : String) : Wire::Chat
          Wire::Chat.new(self, model)
        end

        # The embedding wire for `model`, reporting `ndims` when the caller
        # named a width, else the model's published one, else zero. The width is
        # metadata: it is never sent to the daemon (upstream
        # `OllamaConfig::embedding`).
        def embedding(model : String, ndims : Int32? = nil) : Wire::Embeddings
          Wire::Embeddings.new(self, model, ndims || Ollama.model_dimensions_from_identifier(model) || 0)
        end

        # The model-listing wire (upstream `OllamaConfig::models`).
        def models : Wire::Models
          Wire::Models.new(self)
        end

        # One request to `path`, with the credential only when there is one.
        def request(method : String, path : String) : HTTP::Request
          request = HTTP::Request.new(method, "#{@base_url}#{path}")
          request.headers["Content-Type"] = "application/json"
          unless @api_key.empty?
            request.headers["Authorization"] = "Bearer #{@api_key.expose}"
          end
          request
        end

        # The stored form: the address, and the credential's sentinel.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("base_url", @base_url)
            json.field("api_key", @api_key)
          end
        end

        # The configuration a stored document describes, or an error naming the
        # field this build does not model.
        def self.from_json(string : String) : self
          from_json_value(JSON.parse(string))
        end

        def self.from_json_value(value : JSON::Any) : self
          object = value.as_h
          object.each_key do |key|
            next if FIELDS.includes?(key)

            raise ArgumentError.new("unknown field `#{key}` in a stored Ollama configuration")
          end

          stored = object["api_key"]?.try(&.as_s?) || ""
          new(
            object["base_url"]?.try(&.as_s?) || OLLAMA_API_BASE_URL,
            stored == Crig::Wire::Secret::REDACTED ? "" : stored,
          )
        end
      end
    end
  end
end
