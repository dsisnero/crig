module Crig
  module Providers
    module OpenAI
      module Wire
        # How a dialect sends its credential (upstream
        # `providers::openai::wire::Auth`, #2538).
        enum Auth
          # `Authorization: Bearer <key>`.
          Bearer
          # `Authorization: Bearer <key>`, omitted entirely when the key is
          # empty (a local `llama-server` started without `--api-key`).
          OptionalBearer
          # Azure's `api-key: <key>`.
          ApiKeyHeader

          def to_json(json : JSON::Builder) : Nil
            json.string(to_s)
          end

          # The policy a stored configuration names, or nil when this build
          # does not model it.
          def self.parse?(name : String) : self?
            case name
            when "Bearer"         then Bearer
            when "OptionalBearer" then OptionalBearer
            when "ApiKeyHeader"   then ApiKeyHeader
            end
          end
        end

        # A second credential a dialect accepts, with its own variable and
        # header (upstream `AuthAlternative`). Azure holds this so an account
        # key and an Entra bearer token are not confused for one another.
        struct AuthAlternative
          # The environment variable holding this credential.
          getter api_key_env : String
          # How this credential is sent.
          getter auth : Auth

          def initialize(@api_key_env : String, @auth : Auth)
          end
        end
      end
    end
  end
end
