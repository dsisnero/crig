require "json"
require "./quirks"

module Crig
  module Providers
    module Anthropic
      module Wire
        # A stored dialect this build cannot resolve, or a modified definition
        # named only by its name (upstream `named_dialect`).
        class DialectError < Exception
        end

        # Trim the suffixes a user may paste from the API docs, so a base URL
        # that already names the endpoint does not produce
        # `/v1/messages/v1/messages` (upstream `wire::normalize_base_url`).
        def self.normalize_base_url(base_url : String) : String
          Anthropic.normalize_anthropic_base_url(base_url)
        end

        # Endpoint defaults and capabilities for a Messages-format provider
        # (upstream `wire::Dialect`, #2548): its name, where it lives, the
        # variables holding and overriding its credential, its request-id header
        # and its [`Quirks`].
        #
        # A dialect is an identity, so its stored form is its name; a value that
        # is not the registered constant of that name cannot be persisted by
        # name without losing its payload.
        struct Dialect
          # The provider descriptor name, as records and telemetry spell it.
          getter name : String
          # The default base URL.
          getter base_url : String
          # The environment variable carrying the credential.
          getter api_key_env : String
          # The environment variable overriding the base URL, when the provider
          # documents one.
          getter base_url_env : String?
          # The reply header carrying the provider's transport request id.
          getter request_id_header : String?
          # Everything that is not identity.
          getter quirks : Quirks

          def initialize(
            @name : String,
            @base_url : String,
            @api_key_env : String,
            @base_url_env : String? = nil,
            @request_id_header : String? = nil,
            @quirks : Quirks = Quirks.anthropic,
          )
          end

          # A Messages-format gateway: `request-id` response headers and
          # [`Quirks.gateway`] defaults (upstream `compatible`).
          def self.compatible(
            name : String,
            base_url : String,
            api_key_env : String,
            base_url_env : String? = nil,
          ) : self
            new(name, base_url, api_key_env, base_url_env, "request-id", Quirks.gateway)
          end

          # This dialect at another base URL, which is how a proxy or a regional
          # endpoint is stated. Such a dialect is no longer the registered one,
          # so it cannot be persisted by name.
          def with_base_url(base_url : String) : self
            self.class.new(@name, base_url, @api_key_env, @base_url_env, @request_id_header, @quirks)
          end

          # This dialect with `quirks`.
          def with_quirks(quirks : Quirks) : self
            self.class.new(@name, @base_url, @api_key_env, @base_url_env, @request_id_header, quirks)
          end

          # The `max_tokens` this dialect defaults `model` to: Anthropic's
          # published limit for the model, or the gateway's one ceiling.
          def default_max_tokens(model : String) : Int32?
            case @quirks.max_tokens.kind
            in .by_model?
              Anthropic.default_max_tokens_for_model(model)
            in .fixed?
              @quirks.max_tokens.tokens
            end
          end

          # The dialect's stored form: its registered name.
          def to_json(json : JSON::Builder) : Nil
            unless Dialects.by_name(@name) == self
              raise DialectError.new(
                "an unregistered or modified Anthropic dialect cannot be persisted by name; " \
                "use configuration overrides"
              )
            end
            json.string(@name)
          end

          # The dialect a stored name resolves to, or an error naming it when
          # this build has no such provider.
          def self.from_json(string : String) : self
            from_json_value(JSON.parse(string))
          end

          def self.from_json_value(value : JSON::Any) : self
            name = value.as_s? || raise DialectError.new("an Anthropic dialect is stored by name")
            Dialects.by_name(name) || raise DialectError.new(
              "`#{name}` is not a registered Anthropic dialect"
            )
          end
        end
      end
    end
  end
end
