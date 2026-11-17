require "./provider_config"
require "./provider_id"

module Crig
  module Providers
    module Registry
      # Which provider a reference names (upstream
      # `providers::registry::Provider`, #2419): the registry's preset for a
      # selection, or an explicit configuration carrying its own host and
      # options.
      struct Provider
        enum Kind
          # A registered selection, whose configuration is the registry's
          # preset.
          Registered
          # An explicit configuration, carrying its own host and options.
          Configured
        end

        getter kind : Kind
        getter id_value : ProviderId?
        getter config_value : ProviderConfig?

        private def initialize(
          @kind : Kind,
          @id_value : ProviderId? = nil,
          @config_value : ProviderConfig? = nil,
        )
        end

        def self.registered(selection : ProviderId) : self
          new(Kind::Registered, id_value: selection)
        end

        def self.configured(config : ProviderConfig) : self
          new(Kind::Configured, config_value: config)
        end

        # The catalog selection this provider names, if its dialect is
        # registered: a configured provider's dialect is looked up by name.
        def id : ProviderId?
          case @kind
          in .registered? then @id_value
          in .configured? then @config_value.try(&.id)
          end
        end

        def ==(other : self) : Bool
          case {@kind, other.kind}
          in {.registered?, .registered?}
            @id_value == other.id_value
          in {.configured?, .configured?}
            @config_value.to_json == other.config_value.to_json
          in {_, _}
            false
          end
        end
      end
    end
  end
end
