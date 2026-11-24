require "json"
require "./provider"
require "./ref_error"

module Crig
  module Providers
    module Registry
      # A non-empty model identifier paired with a credential-free provider
      # selection (upstream `providers::registry::ProviderRef`, #2419).
      # Construction validates the identifier; both fields are read-only, so a
      # credential cannot be inserted afterwards — references are persistent
      # recipes, and a host supplies credentials when it builds a configuration
      # from one.
      struct ProviderRef
        # The provider.
        getter provider : Provider
        # The provider's own model identifier. Non-empty: the string form
        # separates the selection from the model at the first `:`, so an empty
        # model has no spelling `parse` would read back.
        getter model : String

        private def initialize(@provider : Provider, @model : String, validated : Bool)
        end

        # A reference to a non-empty `model` on `provider`. Raises
        # `RefError.empty_model` for an empty identifier.
        def self.new(provider : Provider, model : String) : self
          raise RefError.empty_model if model.empty?

          new(provider, model, true)
        end

        # A reference to a non-empty `model` on a registered selection. Raises
        # `RefError.empty_model` for an empty identifier, and
        # `SelectionError.unknown` for a catalog-only provider, which the
        # registry cannot configure.
        def self.registered(selection : ProviderId, model : String) : self
          unless selection.registered?
            raise RefError.from(SelectionError.unknown(selection.vendor))
          end

          new(Provider.registered(selection), model)
        end

        # A reference to a non-empty `model` on an explicit configuration. The
        # credential is removed: references are persistent recipes, and the host
        # supplies credentials through `#config` at construction time.
        #
        # The host stays fixed, even when it is a preset's default. For a
        # provider whose endpoint is derived from its token, build the
        # configuration with the endpoint you intend before creating the
        # reference.
        def self.configured(config : ProviderConfig, model : String) : self
          new(Provider.configured(config.with_credential("")), model)
        end

        # Parse `vendor[/format]:model`.
        #
        # The first `:` separates the selection from the model, so a model
        # identifier may contain `:` and `/` freely.
        def self.parse(text : String) : self
          selection, separator, model = text.partition(':')
          if separator.empty? || model.empty?
            raise RefError.no_model(text)
          end

          begin
            registered(ProviderId.resolve(selection), model)
          rescue error : SelectionError
            raise RefError.from(error)
          end
        end

        # The catalog selection this reference names, if its dialect is
        # registered.
        def id : ProviderId?
          @provider.id
        end

        # The configuration to build from, credentialed with `api_key`: the
        # registry's preset, or the explicit configuration rehydrated.
        def config(api_key : String | Crig::Wire::Secret) : ProviderConfig
          provider = @provider
          case provider.kind
          in .registered?
            selection = provider.id_value || raise "a registered provider names a selection"
            selection.config(api_key) || raise "a reference names a registered selection, not #{selection.vendor}"
          in .configured?
            configuration = provider.config_value || raise "a configured provider holds a configuration"
            configuration.with_credential(api_key)
          end
        end

        # The completion model this reference addresses, credentialed from the
        # environment (upstream `ProviderRef::completion_model`), erased so the
        # caller names only the operation.
        def completion_model(http)
          config(credential_from_env).completion_model(@model, http)
        end

        # The completion model this reference addresses, credentialed with
        # `api_key` (upstream `ProviderRef::completion_model_with`).
        def completion_model_with(api_key : String | Crig::Wire::Secret, http)
          config(api_key).completion_model(@model, http)
        end

        # The credential this reference's vendor reads from the environment. A
        # vendor whose credential is optional reads an unset variable as none.
        private def credential_from_env : String
          selection = @provider.id_value
          if selection.nil?
            # A configured reference names its own vendor, which may be one this
            # build does not register as a preset.
            if configuration = @provider.config_value
              name = configuration.api_key_env
              return Crig::Client.env_optional(name) || ""
            end
            return ""
          end

          name = selection.api_key_env
          raise Crig::ProviderError.request("#{selection} names no credential variable") unless name

          value = Crig::Client.required_env_var(name)
          return value if value.is_a?(String)

          raise Crig::ProviderError.request(value.message || "missing credential for #{selection}")
        end

        # `vendor/format:model` for registered and configured references. This
        # label omits hosts and options; use serialization to preserve them.
        def to_s(io : IO) : Nil
          provider = @provider
          case provider.kind
          in .registered?
            selection = provider.id_value || raise "a registered provider names a selection"
            selection.to_s(io)
          in .configured?
            config = provider.config_value || raise "a configured provider holds a configuration"
            io << config.vendor << '/' << config.format.as_str
          end
          io << ':' << @model
        end

        def ==(other : self) : Bool
          @provider == other.provider && @model == other.model
        end

        def hash(hasher)
          @provider.hash(hasher)
          @model.hash(hasher)
        end

        # A registered reference is its canonical string, so a stored recipe
        # carries no credential and no host. A configured reference is
        # `{config, model}`, which preserves the host and options it states.
        def to_json(json : JSON::Builder) : Nil
          provider = @provider
          case provider.kind
          in .registered?
            json.string(to_s)
          in .configured?
            configuration = provider.config_value || raise "a configured provider holds a configuration"
            json.object do
              json.field "config" { configuration.to_json(json) }
              json.field "model", @model
            end
          end
        end

        # The fields the object form carries, which is also what a wrong shape
        # is reported against.
        REF_FIELDS = %w[config model]

        # A string is a registered reference; an object is an explicit
        # configuration. Anything else, and a defective field, is refused by
        # name.
        def self.new(pull : JSON::PullParser) : self
          case pull.kind
          when .string?
            parse(pull.read_string)
          when .begin_object?
            config = nil
            model = nil
            pull.read_object do |key|
              case key
              when "config"
                raise JSON::ParseException.new("duplicate field `config`", pull.location[0], pull.location[1]) if config
                config = ProviderConfig.new(pull)
              when "model"
                raise JSON::ParseException.new("duplicate field `model`", pull.location[0], pull.location[1]) if model
                model = pull.read_string
              else
                raise JSON::ParseException.new(
                  "unknown field `#{key}`, expected one of #{REF_FIELDS.join(", ")}", pull.location[0], pull.location[1]
                )
              end
            end

            line, column = pull.location
            unless config && model
              missing = config ? "model" : "config"
              raise JSON::ParseException.new("missing field `#{missing}`", line, column)
            end
            configured(config, model)
          else
            raise JSON::ParseException.new(
              "expected a provider reference `vendor[/format]:model`, or an object with " \
              "`config` and `model`",
              pull.location[0],
              pull.location[1],
            )
          end
        rescue error : RefError
          raise JSON::ParseException.new(error.message || "invalid provider reference", pull.location[0], pull.location[1])
        end

        def self.from_json_value(value : JSON::Any) : self
          new(JSON::PullParser.new(value.to_json))
        end
      end
    end
  end
end
