require "json"
require "../../wire/secret"
require "../openai/config"
require "../openai/wire/dialects"
require "./oauth"
require "./wire"

module Crig
  module Providers
    module Copilot
      # Copilot's configuration: plain data, credential redacted (upstream
      # `providers/copilot/wire.rs::CopilotConfig`).
      #
      # The credential is an *exchanged* Copilot session token, not a GitHub
      # OAuth token: [`from_auth`] takes one from an auth context.
      struct CopilotConfig
        # Session-token variables, in precedence order.
        API_KEY_ENVS = ["GITHUB_COPILOT_API_KEY", "COPILOT_API_KEY"]
        # The credential variable a missing-credential error names.
        PRIMARY_API_KEY_ENV = "GITHUB_COPILOT_API_KEY"
        # The base-URL override, in order of precedence.
        BASE_URL_ENVS = ["GITHUB_COPILOT_API_BASE", "COPILOT_BASE_URL"]

        # The exchanged session token. Never serialized (see
        # [`Crig::Wire::Secret`](../../../../wire/secret.cr)).
        getter api_key : Crig::Wire::Secret
        # The API root every path resolves against.
        getter base_url : String

        def initialize(@api_key : Crig::Wire::Secret, @base_url : String)
        end

        # Configure Copilot with an exchanged session token. The endpoint is the
        # one the token names when it names one (see the dialect's
        # `default_endpoint` hook), otherwise the default.
        def self.new(api_key : String | Crig::Wire::Secret) : self
          provider = OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::COPILOT, api_key)
          new(provider.api_key, provider.base_url)
        end

        # Configure Copilot from an exchanged auth context. The context's API
        # base takes precedence over token-derived routing.
        def self.from_auth(context : OAuth::AuthContext) : self
          config = new(context.access_token)
          if api_base = context.api_base
            config.with_base_url(api_base)
          else
            config
          end
        end

        # Read an exchanged token from `GITHUB_COPILOT_API_KEY` or
        # `COPILOT_API_KEY`, and the optional base URL from
        # `GITHUB_COPILOT_API_BASE` or `COPILOT_BASE_URL`. Earlier nonblank
        # variables take precedence. This does not perform a token exchange.
        def self.from_env : self
          api_key = first_env(API_KEY_ENVS) || raise(
            Crig::Client::ProviderClientError.environment_variable(PRIMARY_API_KEY_ENV, "not set")
          )
          config = new(api_key)
          if base_url = first_env(BASE_URL_ENVS)
            config.with_base_url(base_url)
          else
            config
          end
        end

        private def self.first_env(names : Array(String)) : String?
          names.each do |name|
            value = Crig::Client.env_optional(name)
            return value if value && !value.strip.empty?
          end
          nil
        end

        # Override the base URL.
        def with_base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        # The completion wire for `model`, on whichever route answers it.
        def completion(model : String) : CopilotWire
          CopilotWire.new(openai.completion(model), Intent::Panel)
        end

        # The embedding wire for `model`, `ndims` wide when set.
        def embedding(model : String, ndims : Int32? = nil) : OpenAI::Wire::Embeddings
          openai.embedding(model, ndims)
        end

        # The catalogue wire (upstream `CopilotConfig::models`): Copilot's own
        # `GET /models`, which reads the catalogue's `capabilities.type` and takes
        # the editor envelope the calling client stamps.
        def models : Models
          Models.new(openai)
        end

        # The shared configuration this one stands for: the Copilot dialect,
        # the session token and the resolved endpoint.
        def openai : OpenAI::OpenAIConfig
          OpenAI::OpenAIConfig
            .with_key(OpenAI::Wire::Dialects::COPILOT, @api_key)
            .with_base_url(@base_url)
        end

        # Resolve `path`, which starts with `/`, against the base URL.
        def uri(path : String) : String
          "#{@base_url.rstrip('/')}#{path}"
        end

        # The stored form: the credential is a redacted `Secret`, so a scene, a
        # component or a config file never carries it.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("api_key", @api_key)
            json.field("base_url", @base_url)
          end
        end

        # The configuration a stored document describes. A redacted credential
        # reloads empty, so the host supplies it again.
        def self.from_json(string : String) : self
          value = JSON.parse(string)
          stored = value["api_key"]?.try(&.as_s?) || ""
          new(
            Crig::Wire::Secret.new(stored == Crig::Wire::Secret::REDACTED ? "" : stored),
            value["base_url"].as_s,
          )
        end
      end
    end
  end
end
