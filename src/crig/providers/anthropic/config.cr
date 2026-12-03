require "http/client"
require "json"
require "../../wire/secret"
require "./wire/dialects"

module Crig
  module Providers
    module Anthropic
      # The settings of a Messages-format provider (upstream `AnthropicConfig`,
      # `providers/anthropic/wire.rs`, #2548): serializable, with the credential
      # never written out and the dialect stored by name, so a host may store
      # one and rebuild its client (and, once they exist, its wires) from it.
      struct AnthropicConfig
        # The fields a stored configuration may carry; an unknown one is an
        # error rather than a silently dropped setting (upstream
        # `deny_unknown_fields`).
        FIELDS = %w[api_key base_url version betas dialect]

        # The credential, sent as `x-api-key`. Never serialized (see
        # [`Crig::Wire::Secret`](../../../wire/secret.cr)).
        getter api_key : Crig::Wire::Secret
        # The API root, without a trailing `/v1`.
        getter base_url : String
        # The `anthropic-version` header.
        getter version : String
        # The `anthropic-beta` flags, joined with commas when non-empty.
        getter betas : Array(String)
        # Which Messages-format provider this is.
        getter dialect : Wire::Dialect

        def initialize(
          api_key : String | Crig::Wire::Secret = Crig::Wire::Secret.new,
          @base_url : String = ANTHROPIC_API_BASE_URL,
          @version : String = ANTHROPIC_VERSION_LATEST,
          @betas : Array(String) = [] of String,
          @dialect : Wire::Dialect = Wire::Dialects::ANTHROPIC,
        )
          @base_url = Wire.normalize_base_url(@base_url)
          @api_key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
        end

        # Anthropic itself, with default settings.
        def self.new(api_key : String) : self
          with_key(Wire::Dialects::ANTHROPIC, api_key)
        end

        # `dialect` with `api_key`, at the dialect's default base URL and with
        # default settings (upstream #2691, which made this mirror
        # `OpenAIConfig.with_key`: the dialect first, then the credential).
        def self.with_key(dialect : Wire::Dialect, api_key : String | Crig::Wire::Secret) : self
          new(api_key: api_key, base_url: dialect.base_url, dialect: dialect)
        end

        # Anthropic from `ANTHROPIC_API_KEY` and `ANTHROPIC_BASE_URL`.
        def self.from_env : self
          from_env_with(Wire::Dialects::ANTHROPIC)
        end

        # A Messages-format provider from the variables its dialect names.
        def self.from_env_with(dialect : Wire::Dialect) : self
          api_key = Crig::Client.env_required(dialect.api_key_env)
          config = with_key(dialect, api_key)
          if name = dialect.base_url_env
            if base_url = Crig::Client.env_optional(name)
              config = config.with_base_url(base_url)
            end
          end
          config
        end

        # Pin the `anthropic-version` header.
        def with_version(version : String) : self
          self.class.new(@api_key, @base_url, version, @betas.dup, @dialect)
        end

        # Request an `anthropic-beta` flag.
        def with_beta(beta : String) : self
          self.class.new(@api_key, @base_url, @version, @betas + [beta], @dialect)
        end

        # Point the client at another API root, trimming an endpoint a caller
        # pasted from the docs.
        def with_base_url(base_url : String) : self
          self.class.new(@api_key, Wire.normalize_base_url(base_url), @version, @betas.dup, @dialect)
        end

        # Re-supply the credential a reloaded configuration no longer carries.
        def with_api_key(api_key : String | Crig::Wire::Secret) : self
          self.class.new(api_key, @base_url, @version, @betas.dup, @dialect)
        end

        # The Messages wire for `model` (upstream `AnthropicConfig::completion`):
        # the dialect's default `max_tokens` comes with it.
        def completion(model : String) : Wire::Messages
          Wire::Messages.new(self, model)
        end

        # Connect this dialect to the shared native Messages client.
        def client : Client
          Client.new(self)
        end

        # The credential-check wire (upstream `AnthropicConfig::verify`),
        # rebuilt from this configuration rather than a live client.
        def verify : Wire::Verify
          Wire::Verify.new(self)
        end

        # The model-listing wire (upstream `AnthropicConfig::models`).
        def models : Wire::Models
          Wire::Models.new(self)
        end

        # The request headers every Messages-format endpoint takes.
        def headers : HTTP::Headers
          headers = HTTP::Headers{
            "x-api-key"         => @api_key.expose,
            "anthropic-version" => @version,
          }
          headers["anthropic-beta"] = @betas.join(",") unless @betas.empty?
          headers
        end

        # The stored form: no credential, the dialect by name.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("api_key", @api_key)
            json.field("base_url", @base_url)
            json.field("version", @version)
            json.field("betas") { json.array { @betas.each { |beta| json.string(beta) } } }
            json.field("dialect", @dialect)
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

            raise ArgumentError.new("unknown field `#{key}` in a stored Anthropic configuration")
          end

          new(
            api_key: read_secret(object["api_key"]),
            base_url: object["base_url"].as_s,
            version: object["version"].as_s,
            betas: object["betas"].as_a.map(&.as_s),
            dialect: Wire::Dialect.from_json_value(object["dialect"]),
          )
        end

        # The sentinel a stored configuration carries is not a credential.
        private def self.read_secret(value : JSON::Any) : Crig::Wire::Secret
          text = value.as_s
          Crig::Wire::Secret.new(text == Crig::Wire::Secret::REDACTED ? "" : text)
        end
      end
    end
  end
end
