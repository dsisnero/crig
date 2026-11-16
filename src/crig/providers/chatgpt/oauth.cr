require "http/client"
require "json"
require "base64"
require "../../wire/secret"

module Crig
  module Providers
    module ChatGPT
      # OAuth device-code authentication for ChatGPT.
      #
      # Flow:
      # 1. Request a device code from OpenAI's auth endpoint
      # 2. Show the user the verification URL and code
      # 3. Poll for authorization (user visits URL, enters code)
      # 4. Exchange the authorization code for access/refresh tokens
      # 5. Cache tokens to disk for reuse
      # 6. Automatically refresh expired tokens
      module OAuth
        AUTH_BASE                      = "https://auth.openai.com"
        DEVICE_CODE_URL                = "https://auth.openai.com/api/accounts/deviceauth/usercode"
        DEVICE_TOKEN_URL               = "https://auth.openai.com/api/accounts/deviceauth/token"
        OAUTH_TOKEN_URL                = "https://auth.openai.com/oauth/token"
        DEVICE_VERIFY_URL              = "https://auth.openai.com/codex/device"
        CLIENT_ID                      = "app_EMoamEEZ73f0CkXaXp7hrann"
        TOKEN_EXPIRY_SKEW_SECONDS      = 60_i64
        DEVICE_CODE_TIMEOUT_SECONDS    = 15 * 60_i64
        DEVICE_CODE_POLL_SLEEP_SECONDS = 5_u64

        struct DeviceCodePrompt
          getter verification_uri : String
          getter user_code : String

          def initialize(@verification_uri : String, @user_code : String)
          end
        end

        struct AuthRecord
          include JSON::Serializable

          getter access_token : String?
          getter refresh_token : String?
          getter id_token : String?
          getter expires_at : Int64?
          getter account_id : String?

          def initialize(
            @access_token : String? = nil,
            @refresh_token : String? = nil,
            @id_token : String? = nil,
            @expires_at : Int64? = nil,
            @account_id : String? = nil,
          )
          end
        end

        struct DeviceCodeResponse
          getter device_auth_id : String
          getter user_code : String
          getter interval : Int64?

          def initialize(@device_auth_id : String, @user_code : String, @interval : Int64? = nil)
          end

          # The endpoint states the poll interval as a number or as a string, and
          # spells the user code `usercode` on some replies (upstream's
          # `alias = "usercode"` and `deserialize_optional_u64`).
          def self.new(pull : JSON::PullParser) : self
            device_auth_id = nil.as(String?)
            user_code = nil.as(String?)
            interval = nil.as(Int64?)

            pull.read_object do |key|
              case key
              when "device_auth_id"        then device_auth_id = pull.read_string
              when "user_code", "usercode" then user_code = pull.read_string
              when "interval"
                case pull.kind
                when .int?   then interval = pull.read_int
                when .float? then interval = pull.read_float.to_i64
                when .string?
                  text = pull.read_string.strip
                  interval = text.to_i64? unless text.empty?
                else
                  pull.skip
                end
              else
                pull.skip
              end
            end

            id = device_auth_id
            code = user_code
            raise JSON::ParseException.new("device code response requires device_auth_id", 0, 0) unless id
            raise JSON::ParseException.new("device code response requires user_code", 0, 0) unless code

            new(id, code, interval)
          end
        end

        # What a failed token endpoint stated (upstream `OAuthErrorResponse`): the
        # code and, when the endpoint gave one, a description for its caller.
        struct OAuthErrorResponse
          include JSON::Serializable

          getter error : String?
          @[JSON::Field(key: "error_description")]
          getter error_description : String?

          def initialize(@error : String? = nil, @error_description : String? = nil)
          end
        end

        # Whether a failed refresh means the grant itself is dead, and the only
        # answer is to sign in again (upstream
        # `should_reauthenticate_after_refresh`). A gateway failure is not the
        # grant's verdict, whatever code it carries.
        def self.should_reauthenticate_after_refresh?(status : Int32, error_code : String?) : Bool
          (status == 400 || status == 401) && error_code == "invalid_grant"
        end

        # A failed refresh, described the way the endpoint stated it (upstream
        # `format_refresh_error`): the OAuth code and its description when there
        # are any, else the body, else the status alone.
        def self.format_refresh_error(status : Int32, oauth_error : OAuthErrorResponse?, body : String) : String
          prefix = "ChatGPT token refresh failed: #{status_text(status)}"
          code = oauth_error.try(&.error)
          description = oauth_error.try(&.error_description).try(&.strip).presence

          if description
            return "#{prefix} #{code || "unknown_error"} (#{description})"
          end
          return "#{prefix} #{code}" if code
          return "#{prefix} #{body}" unless body.strip.empty?

          prefix
        end

        # `502 Bad Gateway`, or the bare number when this build does not name it.
        def self.status_text(status : Int32) : String
          HTTP::Status.new(status).description.try { |reason| "#{status} #{reason}" } || status.to_s
        end

        # The record a token response becomes (upstream `build_auth_record`): a
        # refresh that omits the refresh token keeps the one already cached.
        def self.build_auth_record(
          tokens : OAuthTokenResponse,
          previous_refresh_token : String?,
        ) : AuthRecord
          expires_at = extract_expiration_timestamp(tokens.access_token)
          account_id = extract_account_id(tokens.id_token) ||
                       extract_account_id(tokens.access_token)

          AuthRecord.new(
            access_token: tokens.access_token,
            refresh_token: tokens.refresh_token || previous_refresh_token,
            id_token: tokens.id_token,
            expires_at: expires_at,
            account_id: account_id,
          )
        end

        # The claims an id or access token carries, when it decodes.
        def self.token_claims(token : String?) : JSON::Any?
          return unless token

          parts = token.split('.')
          return if parts.size < 2

          JSON.parse(Base64.decode_string(parts[1]))
        rescue JSON::ParseException
          nil
        end

        def self.extract_expiration_timestamp(token : String?) : Int64?
          token_claims(token).try(&.["exp"]?).try(&.as_i64?)
        end

        def self.extract_account_id(token : String?) : String?
          auth = token_claims(token).try(&.["https://api.openai.com/auth"]?).try(&.as_h?)
          auth.try(&.["chatgpt_account_id"]?).try(&.as_s?)
        end

        struct DeviceTokenResponse
          include JSON::Serializable

          getter authorization_code : String
          getter code_verifier : String

          def initialize(@authorization_code : String, @code_verifier : String)
          end
        end

        struct OAuthTokenResponse
          include JSON::Serializable

          getter access_token : String
          getter refresh_token : String?
          getter id_token : String?

          def initialize(@access_token : String, @refresh_token : String? = nil, @id_token : String? = nil)
          end
        end

        # What the authenticator resolved: the token and the account it
        # belongs to. The token is a `Wire::Secret`, so every rendering of this
        # value — and of the field itself — is the sentinel; `expose` is the one
        # way to reach it (upstream #2546).
        struct AuthContext
          getter access_token : Crig::Wire::Secret
          getter account_id : String?

          def initialize(access_token : String | Crig::Wire::Secret, @account_id : String? = nil)
            @access_token = access_token.is_a?(Crig::Wire::Secret) ? access_token : Crig::Wire::Secret.from(access_token)
          end
        end

        class Authenticator
          getter? authorized : Bool = false

          def initialize(
            @auth_file : String? = nil,
            @on_device_code : Proc(DeviceCodePrompt, Nil)? = nil,
          )
          end

          # Get a valid auth context, either from cache or via device code flow.
          def auth_context : AuthContext
            record = read_auth_record

            # Return cached token if still valid
            if access_token = record.access_token
              unless token_expired?(record.expires_at)
                account_id = record.account_id ||
                             OAuth.extract_account_id(record.id_token) ||
                             OAuth.extract_account_id(access_token)
                return AuthContext.new(access_token, account_id)
              end
            end

            # Try refresh
            if refresh_token = record.refresh_token
              refreshed = refresh_tokens(refresh_token)
              if refreshed
                write_auth_record(refreshed)
                return AuthContext.new(
                  # ameba:disable Lint/NotNil
                  refreshed.access_token.not_nil!,
                  refreshed.account_id,
                )
              end
            end

            # Full device code flow
            fresh = login_device_flow
            write_auth_record(fresh)
            # ameba:disable Lint/NotNil
            AuthContext.new(fresh.access_token.not_nil!, fresh.account_id)
          rescue ex : AuthError
            raise ex
          end

          private def read_auth_record : AuthRecord
            return AuthRecord.new unless @auth_file
            File.read(@auth_file).try { |content| AuthRecord.from_json(content) } || AuthRecord.new
          rescue File::NotFoundError
            AuthRecord.new
          end

          private def write_auth_record(record : AuthRecord) : Nil
            return unless @auth_file
            # ameba:disable Lint/NotNil
            dir = File.dirname(@auth_file.not_nil!)
            Dir.mkdir_p(dir)
            # ameba:disable Lint/NotNil
            File.write(@auth_file.not_nil!, record.to_json)
          end

          private def token_expired?(expires_at : Int64?) : Bool
            return true unless expires_at
            now = Time.utc.to_unix
            now >= expires_at - TOKEN_EXPIRY_SKEW_SECONDS
          end

          private def login_device_flow : AuthRecord
            # Step 1: Request device code
            client = HTTP::Client.new(URI.parse(DEVICE_CODE_URL))
            response = client.post(
              URI.parse(DEVICE_CODE_URL).path,
              headers: HTTP::Headers{"Content-Type" => "application/json"},
              body: %({"client_id":"#{CLIENT_ID}"}),
            )
            raise AuthError.new("Device code request failed: #{response.status_code} #{response.body}") unless response.success?

            device = DeviceCodeResponse.from_json(response.body)

            # Step 2: Show user the code
            prompt = DeviceCodePrompt.new(DEVICE_VERIFY_URL, device.user_code)
            if handler = @on_device_code
              handler.call(prompt)
            else
              puts "Sign in with ChatGPT:"
              puts "1) Visit #{prompt.verification_uri}"
              puts "2) Enter code: #{prompt.user_code}"
              puts "Do not share this device code."
            end

            # Step 3: Poll for authorization
            interval = device.interval || DEVICE_CODE_POLL_SLEEP_SECONDS.to_i64
            authorization_code = nil
            code_verifier = nil
            start = Time.monotonic

            loop do
              if (Time.monotonic - start).total_seconds.to_i64 >= DEVICE_CODE_TIMEOUT_SECONDS
                raise AuthError.new("Timed out waiting for ChatGPT device authorization")
              end

              poll_response = client.post(
                URI.parse(DEVICE_TOKEN_URL).path,
                headers: HTTP::Headers{"Content-Type" => "application/json"},
                body: %({"device_auth_id":"#{device.device_auth_id}","user_code":"#{device.user_code}"}),
              )

              if poll_response.success?
                token = DeviceTokenResponse.from_json(poll_response.body)
                authorization_code = token.authorization_code
                code_verifier = token.code_verifier
                break
              end

              if poll_response.status_code == 403 || poll_response.status_code == 404
                sleep interval.seconds
                next
              end

              raise AuthError.new("ChatGPT device authorization failed: #{poll_response.status_code} #{poll_response.body}")
            end

            raise AuthError.new("Failed to get authorization code") unless authorization_code

            # Step 4: Exchange for tokens
            token_client = HTTP::Client.new(URI.parse(OAUTH_TOKEN_URL))
            redirect_uri = "#{AUTH_BASE}/deviceauth/callback"
            form_body = HTTP::Params.encode({
              "grant_type"    => "authorization_code",
              "code"          => authorization_code,
              "redirect_uri"  => redirect_uri,
              "client_id"     => CLIENT_ID,
              "code_verifier" => code_verifier || "",
            })

            token_response = token_client.post(
              URI.parse(OAUTH_TOKEN_URL).path,
              headers: HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"},
              body: form_body,
            )
            raise AuthError.new("Token exchange failed: #{token_response.status_code} #{token_response.body}") unless token_response.success?

            tokens = OAuthTokenResponse.from_json(token_response.body)
            OAuth.build_auth_record(tokens, nil)
          end

          private def refresh_tokens(refresh_token : String) : AuthRecord?
            client = HTTP::Client.new(URI.parse(OAUTH_TOKEN_URL))
            form_body = HTTP::Params.encode({
              "client_id"     => CLIENT_ID,
              "grant_type"    => "refresh_token",
              "refresh_token" => refresh_token,
              "scope"         => "openid profile email",
            })

            response = client.post(
              URI.parse(OAUTH_TOKEN_URL).path,
              headers: HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"},
              body: form_body,
            )

            unless response.success?
              oauth_error = parse_oauth_error(response.body)
              # A dead grant is the one answer that needs a new sign-in; every
              # other failure is reported with the endpoint's own words.
              return if OAuth.should_reauthenticate_after_refresh?(
                          response.status_code, oauth_error.try(&.error),
                        )

              raise AuthError.new(
                OAuth.format_refresh_error(response.status_code, oauth_error, response.body),
              )
            end

            tokens = OAuthTokenResponse.from_json(response.body)
            OAuth.build_auth_record(tokens, refresh_token)
          rescue JSON::ParseException
            raise AuthError.new(
              OAuth.format_refresh_error(response.status_code, nil, response.body),
            )
          rescue error : IO::Error
            raise AuthError.new("ChatGPT token refresh failed: #{error.message}")
          end

          # The error envelope a failed token endpoint states, when it states one.
          private def parse_oauth_error(body : String) : OAuthErrorResponse?
            OAuthErrorResponse.from_json(body)
          rescue JSON::ParseException
            nil
          end
        end

        class AuthError < Exception
          def initialize(message : String)
            super(message)
          end
        end
      end
    end
  end
end
