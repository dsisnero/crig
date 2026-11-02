module Crig
  module Providers
    module OpenAI
      module Wire
        # The caller identity a gateway requires on every request (upstream
        # `wire::Identity`, #2538): ChatGPT's gateway asks which client is
        # calling. The environment variables named here override the resolved
        # values.
        struct Identity
          # The `originator` header's default value.
          getter originator : String
          # The environment variable overriding `originator`.
          getter originator_env : String
          # The environment variable overriding `user-agent`.
          getter user_agent_env : String
          # Whether every request carries a fresh `session_id` header.
          getter? session_ids : Bool

          def initialize(
            @originator : String,
            @originator_env : String,
            @user_agent_env : String,
            @session_ids : Bool = false,
          )
          end
        end

        # The identity a gateway requires on every request, resolved (upstream
        # `wire::CallerIdentity`). Stored with the configuration, so a reloaded
        # wire tells the gateway the same thing.
        struct CallerIdentity
          # The `originator` header.
          getter originator : String
          # The `user-agent` header.
          getter user_agent : String

          def initialize(@originator : String, @user_agent : String)
          end

          # The user agent a gateway that asks for one is told: the crate, the
          # host, and who is calling (upstream `default_user_agent`).
          def self.default_user_agent(originator : String) : String
            "rig/#{Crig::VERSION} (#{host_os} #{host_arch}; #{originator})"
          end

          private def self.host_os : String
            {% if flag?(:darwin) %}
              "macos"
            {% elsif flag?(:linux) %}
              "linux"
            {% elsif flag?(:windows) %}
              "windows"
            {% elsif flag?(:freebsd) %}
              "freebsd"
            {% else %}
              "unknown"
            {% end %}
          end

          private def self.host_arch : String
            {% if flag?(:x86_64) %}
              "x86_64"
            {% elsif flag?(:aarch64) %}
              "aarch64"
            {% else %}
              "unknown"
            {% end %}
          end

          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("originator", @originator)
              json.field("user_agent", @user_agent)
            end
          end

          # Read a stored identity, refusing a field this build does not model
          # (upstream `deny_unknown_fields`).
          def self.from_json_value(value : JSON::Any) : self
            object = value.as_h
            object.each_key do |key|
              next if key == "originator" || key == "user_agent"

              raise ArgumentError.new("unknown field `#{key}` in a stored caller identity")
            end
            new(
              originator: object["originator"].as_s,
              user_agent: object["user_agent"].as_s,
            )
          end
        end
      end
    end
  end
end
