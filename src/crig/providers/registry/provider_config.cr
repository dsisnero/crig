require "json"
require "./format"
require "./provider_id"
require "../openai/config"
require "../anthropic/config"
require "../gemini/config"
require "../../serve/erased_handler"
require "../../serve/completion_model_adapter"

module Crig
  module Providers
    module Registry
      # A provider configuration tagged by protocol family, such as
      # `{"openai": {…}}` (upstream `providers::registry::ProviderConfig`,
      # #2538). Every stored field is the configuration's own, so a host may
      # persist one and rebuild it; the credential is never written.
      struct ProviderConfig
        getter openai : Crig::Providers::OpenAI::OpenAIConfig?
        getter anthropic : Crig::Providers::Anthropic::AnthropicConfig?
        getter gemini : Crig::Providers::Gemini::GeminiConfig?

        private def initialize(
          @openai : Crig::Providers::OpenAI::OpenAIConfig? = nil,
          @anthropic : Crig::Providers::Anthropic::AnthropicConfig? = nil,
          @gemini : Crig::Providers::Gemini::GeminiConfig? = nil,
        )
        end

        # An OpenAI-shaped provider, on either of its two endpoints.
        def self.open_ai(config : Crig::Providers::OpenAI::OpenAIConfig) : self
          new(openai: config)
        end

        # A Messages-format provider.
        def self.anthropic(config : Crig::Providers::Anthropic::AnthropicConfig) : self
          new(anthropic: config)
        end

        # Gemini.
        def self.gemini(config : Crig::Providers::Gemini::GeminiConfig) : self
          new(gemini: config)
        end

        # Build a registered selection's preset with `api_key`. A catalog-only
        # provider has no preset — `ProviderId#config` answers nil for it before
        # reaching here — so this states the gap rather than building one.
        def self.for(selection : ProviderId, api_key : String | Crig::Wire::Secret) : self
          case selection.format
          in Format::OpenAi
            open_ai(
              Crig::Providers::OpenAI::OpenAIConfig.with_key(
                Crig::Providers::OpenAI::Wire::Dialects.by_name(selection.vendor) ||
                Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
                api_key,
              )
            )
          in Format::Anthropic
            anthropic(
              Crig::Providers::Anthropic::AnthropicConfig.with_dialect(
                api_key,
                Crig::Providers::Anthropic::Wire::Dialects.by_name(selection.vendor) ||
                Crig::Providers::Anthropic::Wire::Dialects::ANTHROPIC,
              )
            )
          in Format::Gemini
            gemini(Crig::Providers::Gemini::GeminiConfig.new(api_key))
          in nil
            raise "a catalog-only provider has no preset (#{selection.vendor})"
          end
        end

        # The configuration family, independently of catalog membership.
        def format : Format
          return Format::OpenAi if @openai
          return Format::Anthropic if @anthropic

          Format::Gemini
        end

        # The configured dialect's name, including dialects this build does not
        # register as a preset.
        def vendor : String
          if provider = @openai
            return provider.dialect.name
          end
          if provider = @anthropic
            return provider.dialect.name
          end

          Crig::Providers::Gemini::PROVIDER_NAME
        end

        # The completion handler this configuration addresses (upstream
        # `ProviderConfig::completion_handler`): the model under `label`, erased,
        # so a host registers it on the bus instead of holding a model.
        #
        # Everything a handler needs is already here — the wire knows its own
        # cost, contract, route and envelope — so this is the model door plus the
        # adapter, and it fails exactly where the model door does (Gemini's
        # generate-content wire is Phase 9's).
        def completion_handler(label : String, model : String, http) : Crig::Serve::ErasedHandler
          Crig::Serve::ErasedHandler.new(
            Crig::Serve::CompletionModelAdapter.new(label, completion_model(model, http)),
          )
        end

        # The completion model this configuration addresses, erased (upstream
        # `ProviderConfig::completion_model`): each format builds its own wire
        # over `http`, and erasure hides which one it was.
        #
        # Gemini's generate-content wire is Phase 9's deferred work, so that
        # branch states the gap instead of returning a model that cannot send.
        def completion_model(model : String, http)
          transport = Crig::Driver::HttpTransport.new(http)
          if provider = @openai
            return erased_completion(provider.completion(model), transport)
          end
          if provider = @anthropic
            return erased_completion(provider.completion(model), transport)
          end

          raise Crig::ProviderError.request(
            "Gemini's completion wire is not ported yet (plans/v43.md Phase 9); " \
            "the registry can build OpenAI- and Anthropic-shaped models",
          )
        end

        # One erased completion model per wire: a union of wires resolves no
        # `Op`, so each is stated.
        private def erased_completion(wire : Crig::Providers::OpenAI::Wire::OpenAiWire, transport)
          Crig::Driver::Model.new(wire, transport).erase
        end

        private def erased_completion(wire : Crig::Providers::Anthropic::Wire::Messages, transport)
          Crig::Driver::Model.new(wire, transport).erase
        end

        # The environment variable this configuration's credential is read from
        # (upstream `ProviderConfig::api_key_env`). A vendor whose credential is
        # optional reads an unset variable as no credential.
        def api_key_env : String
          if provider = @openai
            return provider.dialect.api_key_env
          end
          if provider = @anthropic
            return provider.dialect.api_key_env
          end

          Crig::Providers::Gemini::API_KEY_ENV
        end

        # The catalog selection with this dialect's name, if registered.
        def id : ProviderId?
          ProviderId.new(vendor, format)
        end

        # The base URL this configuration sends requests to. Endpoint paths,
        # such as `/chat/completions` or `/v1/messages`, resolve against it. A
        # route the dialect serves at the server root drops a trailing `/v1`
        # first.
        #
        # A Copilot preset built with a session token holds the endpoint that
        # token names, and `#with_credential` keeps the URL it finds.
        def base_url : String
          if provider = @openai
            return provider.base_url
          end
          if provider = @anthropic
            return provider.base_url
          end

          require_gemini.base_url
        end

        # The same configuration sending to `base_url`, such as a proxy, with
        # every other setting kept. A Messages-format configuration normalizes
        # the URL with its dialect's own rule.
        def with_base_url(base_url : String) : self
          if provider = @openai
            return self.class.open_ai(provider.with_base_url(base_url))
          end
          if provider = @anthropic
            return self.class.anthropic(provider.with_base_url(base_url))
          end

          self.class.gemini(require_gemini.with_base_url(base_url))
        end

        # Whether the credential is empty, as it is after a serialization
        # round-trip because a secret omits its value.
        def unauthenticated? : Bool
          if provider = @openai
            return provider.api_key.empty?
          end
          if provider = @anthropic
            return provider.api_key.empty?
          end

          require_gemini.api_key.empty?
        end

        # The same configuration with `api_key` as its credential: how a host
        # rehydrates a configuration it loaded from data.
        def with_credential(api_key : String | Crig::Wire::Secret) : self
          if provider = @openai
            return self.class.open_ai(provider.with_api_key(api_key))
          end
          if provider = @anthropic
            return self.class.anthropic(provider.with_api_key(api_key))
          end

          self.class.gemini(require_gemini.with_api_key(api_key))
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            if provider = @openai
              json.field "openai" { provider.to_json(json) }
            elsif provider = @anthropic
              json.field "anthropic" { provider.to_json(json) }
            else
              json.field "gemini" { require_gemini.to_json(json) }
            end
          end
        end

        private def require_gemini : Crig::Providers::Gemini::GeminiConfig
          @gemini || raise "provider configuration is not gemini-shaped"
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end

        # One tagged configuration. An unknown tag and a defective payload are
        # both refused by name, so stored data that no longer matches this
        # build reports what was wrong.
        def self.new(pull : JSON::PullParser) : self
          value = JSON::Any.new(pull)
          object = value.as_h?
          unless object && object.size == 1
            raise JSON::ParseException.new(
              "a provider configuration is a single tagged object", pull.location[0], pull.location[1]
            )
          end

          tag, payload = object.first
          case tag
          when "openai"
            open_ai(Crig::Providers::OpenAI::OpenAIConfig.from_json_value(payload))
          when "anthropic"
            anthropic(Crig::Providers::Anthropic::AnthropicConfig.from_json_value(payload))
          when "gemini"
            gemini(Crig::Providers::Gemini::GeminiConfig.from_json(payload.to_json))
          else
            raise JSON::ParseException.new(
              "`#{tag}` is not a protocol family (#{Format.names})", pull.location[0], pull.location[1]
            )
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          new(JSON::PullParser.new(value.to_json))
        end
      end
    end
  end
end
