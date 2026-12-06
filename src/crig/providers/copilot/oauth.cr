require "http/client"
require "json"
require "base64"
require "digest/sha256"
require "../../wire/secret"

module Crig
  module Providers
    module Copilot
      # OAuth device-code authentication for GitHub Copilot.
      #
      # Flow:
      # 1. Request device code from GitHub
      # 2. Show user the verification URL and code
      # 3. Poll for access token
      # 4. Exchange GitHub token for Copilot API key
      # 5. Cache API key to disk for reuse
      module OAuth
        GITHUB_CLIENT_ID        = "Iv1.b507a08c87ecfe98"
        GITHUB_DEVICE_CODE_URL  = "https://github.com/login/device/code"
        GITHUB_ACCESS_TOKEN_URL = "https://github.com/login/oauth/access_token"
        GITHUB_API_KEY_URL      = "https://api.github.com/copilot_internal/v2/token"

        DEVICE_CODE_POLL_SLEEP_SECONDS = 5_u64
        DEVICE_CODE_TIMEOUT_SECONDS    = 15 * 60_u64
        DEVICE_CODE_SLOW_DOWN_SECONDS  = 5_u64

        # The shared device-code prompt and auth failure (upstream
        # `providers/internal/auth.rs`).
        alias DeviceCodePrompt = Crig::Providers::Internal::Auth::DeviceCodePrompt
        alias AuthError = Crig::Providers::Internal::Auth::AuthError

        struct DeviceCodeResponse
          include JSON::Serializable

          getter device_code : String
          getter user_code : String
          getter verification_uri : String
          getter expires_in : Int64?
          getter interval : Int64?

          def initialize(
            @device_code : String,
            @user_code : String,
            @verification_uri : String,
            @expires_in : Int64? = nil,
            @interval : Int64? = nil,
          )
          end
        end

        struct AccessTokenResponse
          include JSON::Serializable

          getter access_token : String?
          getter token_type : String?
          getter error : String?
          getter error_description : String?
          getter interval : Int64?

          def initialize(
            @access_token : String? = nil,
            @token_type : String? = nil,
            @error : String? = nil,
            @error_description : String? = nil,
            @interval : Int64? = nil,
          )
          end

          def success? : Bool
            !@access_token.nil?
          end
        end

        struct CopilotApiKeyRecord
          include JSON::Serializable

          getter token : String?
          getter expires_at : Int64?
          getter endpoints : Endpoints?
          # The GitHub bootstrap token this key was minted from, hashed: a cached
          # key is reused only for the token that asked for it (upstream
          # `bootstrap_token_fingerprint`).
          @[JSON::Field(emit_null: false)]
          getter bootstrap_token_fingerprint : String?

          def initialize(
            @token : String? = nil,
            @expires_at : Int64? = nil,
            @endpoints : Endpoints? = nil,
            @bootstrap_token_fingerprint : String? = nil,
          )
          end

          struct Endpoints
            include JSON::Serializable

            getter api : String?
            getter gateway : String?

            def initialize(@api : String? = nil, @gateway : String? = nil)
            end
          end

          # The API base this record names, when it names one: GitHub assigns a
          # per-account host, so the record carries it rather than the build.
          def api_base : String?
            @endpoints.try(&.api)
          end

          # The same record, bound to the bootstrap token that minted it.
          def bind_to_bootstrap_token(bootstrap_token : String) : self
            self.class.new(
              @token,
              @expires_at,
              @endpoints,
              OAuth.bootstrap_token_fingerprint(bootstrap_token),
            )
          end

          # Whether the cached key is still worth sending at all: present,
          # non-blank, and not expired.
          def has_live_api_key? : Bool
            token = @token
            return false if token.nil? || token.strip.empty?

            expires_at = @expires_at
            expires_at.nil? || expires_at > Time.utc.to_unix
          end

          # Whether the record was minted from `bootstrap_token`.
          def matches_bootstrap_token?(bootstrap_token : String) : Bool
            @bootstrap_token_fingerprint == OAuth.bootstrap_token_fingerprint(bootstrap_token)
          end

          # Whether an explicit GitHub-token sign-in may reuse this key: it must
          # be live *and* minted from that token.
          def can_reuse_for_bootstrap_token?(bootstrap_token : String) : Bool
            has_live_api_key? && matches_bootstrap_token?(bootstrap_token)
          end

          # Whether an OAuth sign-in may reuse this key. A sign-in that names no
          # bootstrap token cannot tell keys apart, so a live key is reused; one
          # that names a token must match it.
          def can_reuse_for_oauth?(bootstrap_token : String?) : Bool
            return false unless has_live_api_key?

            token = bootstrap_token
            return true unless token

            matches_bootstrap_token?(token)
          end
        end

        struct CopilotApiKeyResponse
          include JSON::Serializable

          getter token : String
          getter expires_at : Int64
          getter endpoints : Endpoints?
          getter refresh_in : Int64?

          def initialize(
            @token : String,
            @expires_at : Int64,
            @endpoints : Endpoints? = nil,
            @refresh_in : Int64? = nil,
          )
          end

          struct Endpoints
            include JSON::Serializable

            getter api : String?
            getter gateway : String?

            def initialize(@api : String? = nil, @gateway : String? = nil)
            end
          end
        end

        # What the authenticator resolved: the session token, the account it
        # belongs to, and the API base GitHub assigned it. The token is a
        # `Wire::Secret`, so every rendering of this value — and of the field
        # itself — is the sentinel; `expose` is the one way to reach it
        # (upstream #2546).
        struct AuthContext
          getter access_token : Crig::Wire::Secret
          getter account_id : String?
          # The per-account API base the exchange named, when it named one:
          # GitHub assigns a host per account, so the context carries it rather
          # than the build.
          getter api_base : String?

          def initialize(
            access_token : String | Crig::Wire::Secret,
            @account_id : String? = nil,
            @api_base : String? = nil,
          )
            @access_token = access_token.is_a?(Crig::Wire::Secret) ? access_token : Crig::Wire::Secret.from(access_token)
          end
        end

        class Authenticator
          def initialize(
            @api_key_file : String? = nil,
            @on_device_code : Proc(DeviceCodePrompt, Nil)? = nil,
          )
          end

          # Get a valid Copilot API key, either from cache or via device code flow.
          def auth_context : AuthContext
            record = read_api_key_record

            # Return cached key if still valid
            if token = record.token
              unless token_expired?(record.expires_at)
                return AuthContext.new(token, api_base: record.api_base)
              end
            end

            # Full device code flow
            fresh = login_device_flow
            write_api_key_record(fresh)
            AuthContext.new(fresh.token, api_base: fresh.endpoints.try(&.api))
          rescue ex : AuthError
            raise ex
          end

          private def read_api_key_record : CopilotApiKeyRecord
            return CopilotApiKeyRecord.new unless @api_key_file
            # ameba:disable Lint/NotNil
            File.read(@api_key_file.not_nil!).try { |content| CopilotApiKeyRecord.from_json(content) } || CopilotApiKeyRecord.new
          rescue File::NotFoundError
            CopilotApiKeyRecord.new
          end

          private def write_api_key_record(record : CopilotApiKeyRecord) : Nil
            return unless @api_key_file

            Crig::Providers::Internal::Auth::Device.write_json_record(@api_key_file, record)
          end

          private def token_expired?(expires_at : Int64?) : Bool
            # Copilot's cached key expires at its stated second, with no skew.
            Crig::Providers::Internal::Auth::Device.token_expired?(expires_at, 0_i64)
          end

          private def login_device_flow : CopilotApiKeyRecord
            # Step 1: Request device code
            code_client = HTTP::Client.new(URI.parse(GITHUB_DEVICE_CODE_URL))
            form = HTTP::Params.encode({"client_id" => GITHUB_CLIENT_ID, "scope" => "read:user"})
            response = code_client.post(
              URI.parse(GITHUB_DEVICE_CODE_URL).path,
              headers: HTTP::Headers{
                "Content-Type" => "application/x-www-form-urlencoded",
                "Accept"       => "application/json",
              },
              body: form,
            )
            raise AuthError.new("Device code request failed: #{response.status_code} #{response.body}") unless response.success?

            device = DeviceCodeResponse.from_json(response.body)

            # Step 2: Show user the code
            prompt = DeviceCodePrompt.new(device.verification_uri, device.user_code)
            if handler = @on_device_code
              handler.call(prompt)
            else
              puts "Sign in with GitHub Copilot:"
              puts "1) Visit #{prompt.verification_uri}"
              puts "2) Enter code: #{prompt.user_code}"
            end

            # Step 3: Poll for access token
            interval = device.interval || DEVICE_CODE_POLL_SLEEP_SECONDS.to_i64
            timeout_seconds = device.expires_in || DEVICE_CODE_TIMEOUT_SECONDS.to_i64
            access_token = nil
            start = Time.monotonic

            loop do
              if (Time.monotonic - start).total_seconds.to_i64 >= timeout_seconds
                raise AuthError.new("Timed out waiting for GitHub device authorization")
              end

              poll_form = HTTP::Params.encode({
                "client_id"   => GITHUB_CLIENT_ID,
                "device_code" => device.device_code,
                "grant_type"  => "urn:ietf:params:oauth:grant-type:device_code",
              })

              token_client = HTTP::Client.new(URI.parse(GITHUB_ACCESS_TOKEN_URL))
              token_response = token_client.post(
                URI.parse(GITHUB_ACCESS_TOKEN_URL).path,
                headers: HTTP::Headers{
                  "Content-Type" => "application/x-www-form-urlencoded",
                  "Accept"       => "application/json",
                },
                body: poll_form,
              )

              token_result = AccessTokenResponse.from_json(token_response.body)

              if token_result.success?
                access_token = token_result.access_token
                break
              end

              case token_result.error
              when "authorization_pending"
                sleep interval.seconds
              when "slow_down"
                interval = DEVICE_CODE_SLOW_DOWN_SECONDS.to_i64
                sleep interval.seconds
              else
                raise AuthError.new("GitHub device authorization failed: #{token_result.error} #{token_result.error_description}")
              end
            end

            raise AuthError.new("Failed to get GitHub access token") unless access_token

            # Step 4: Exchange for Copilot API key
            api_client = HTTP::Client.new(URI.parse(GITHUB_API_KEY_URL))
            api_response = api_client.get(
              URI.parse(GITHUB_API_KEY_URL).path,
              headers: HTTP::Headers{
                "Authorization" => "token #{access_token}",
                "Accept"        => "application/json",
              },
            )
            raise AuthError.new("Copilot API key request failed: #{api_response.status_code} #{api_response.body}") unless api_response.success?

            self.class.exchange_api_key(api_response.body)
          end

          # The exchanged key, refused when the endpoint states no token or a
          # blank one (upstream `refresh_api_key`'s "did not include a token").
          # The exchange states the same record the cache keeps, so a reply that
          # omits a field still parses and is checked here.
          def self.exchange_api_key(body : String) : CopilotApiKeyRecord
            record = CopilotApiKeyRecord.from_json(body)
            if record.token.nil? || record.token.as(String).strip.empty?
              raise AuthError.new("GitHub Copilot API key response did not include a token")
            end

            record
          end
        end

        # The fingerprint a cached API key is bound to (upstream
        # `bootstrap_token_fingerprint`). Upstream hashes with Rust's
        # `DefaultHasher`; the port uses a SHA-256 prefix, because the binding is
        # local to the one cache — a key stored by either build simply fails to
        # match the other's fingerprint and is refreshed, never mis-reused.
        def self.bootstrap_token_fingerprint(bootstrap_token : String) : String
          Digest::SHA256.hexdigest(bootstrap_token)[0, 16]
        end

        # The device-flow poll interval a response states, clamped to at least a
        # second and defaulting to the build's own wait.
        def self.normalize_poll_interval_seconds(interval : UInt64?) : UInt64
          Math.max(interval || DEVICE_CODE_POLL_SLEEP_SECONDS, 1_u64)
        end

        # How long to wait after a poll failed: unchanged while pending, longer
        # when GitHub asks the client to slow down, and an error for a poll that
        # ends the flow (upstream `next_poll_interval_seconds`).
        def self.next_poll_interval_seconds(
          current_interval : UInt64,
          error : String?,
          error_description : String?,
        ) : UInt64
          case error
          when "authorization_pending"
            current_interval
          when "slow_down"
            current_interval &+ DEVICE_CODE_SLOW_DOWN_SECONDS
          when "expired_token"
            raise AuthError.new("GitHub device authorization expired before it completed")
          when "access_denied"
            raise AuthError.new("GitHub device authorization was denied")
          when nil
            raise AuthError.new("GitHub device authorization failed: unknown error")
          else
            raise AuthError.new(format_oauth_error("GitHub device authorization failed", error, error_description))
          end
        end

        # `prefix: error (description)`, with the description only when the
        # endpoint stated one.
        def self.format_oauth_error(prefix : String, error : String, description : String?) : String
          trimmed = description.try(&.strip).presence
          trimmed ? "#{prefix}: #{error} (#{trimmed})" : "#{prefix}: #{error}"
        end

        # Whether a failed request may be retried once with a fresh access token:
        # only an auth-shaped refusal says the token was stale (upstream
        # `should_retry_with_fresh_access_token_status`).
        def self.should_retry_with_fresh_access_token_status?(status : Int32?) : Bool
          status == 401 || status == 403
        end
      end
    end
  end
end
