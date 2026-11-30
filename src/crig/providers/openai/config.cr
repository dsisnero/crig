require "json"
require "random/secure"
require "../../wire/secret"
require "../../encode_error"
require "./wire"
require "./responses_api"
require "./wire/auth"
require "./wire/caller_identity"
require "./wire/dialect"
require "./wire/dialects"
require "./wire/route"
require "./wire/sub_route"
require "./wire/responses_quirks"
require "./wire/chat/chat_wire"
require "./wire/route/open_ai_wire"
require "./responses_api/wire"

module Crig
  module Providers
    module OpenAI
      # The settings of an OpenAI-shaped provider (upstream
      # `providers::openai::wire::OpenAIConfig`, #2538): serializable, with the
      # credential never written out, and the dialect selected by name.
      #
      # A host that stores a wire stores its configuration: every wire this
      # configuration builds is serializable and reloads without a credential,
      # and [`#chat`], [`#responses`] and [`#completion`] also rebuild one from
      # a configuration the host reloaded itself. Upstream puts this
      # configuration on a transport with `connect`; the port's provider
      # clients own their transport (the client collapse is Phase 3), so a
      # client builds its wires from the configuration instead.
      struct OpenAIConfig
        # The fields a stored configuration may carry; an unknown one is an
        # error rather than a silently dropped setting (upstream
        # `deny_unknown_fields`).
        FIELDS = %w[
          api_key base_url dialect route api_version audio_api_version auth
          sub_route account_id instructions identity system_instructions
        ]

        # The credential. Never serialized (see
        # [`Crig::Wire::Secret`](../../../../wire/secret.cr)).
        getter api_key : Crig::Wire::Secret
        # The base URL every path resolves against.
        getter base_url : String
        # Which OpenAI-shaped provider this is.
        getter dialect : Wire::Dialect
        # The completion endpoint this configuration uses when it differs from
        # the dialect's flagship. Nil leaves the dialect's route in charge.
        getter route_override : Wire::Route?
        # Azure's `api-version` query parameter, which every Azure route
        # requires. Nil for every other dialect.
        getter api_version : String?
        # Azure's speech `api-version`, which its speech endpoint versions
        # separately. Nil falls back to [`#api_version`].
        getter audio_api_version : String?
        # How this configuration's credential is sent: the dialect's policy,
        # except when the credential came from the dialect's
        # [`Wire::AuthAlternative`].
        getter auth : Wire::Auth
        # Which sub-provider the Hugging Face router forwards to. Nil behaves
        # as the router's own default.
        getter sub_route : Wire::SubRoute?
        # The account the credential belongs to, when the gateway asks which
        # (`ChatGPT-Account-Id`).
        getter account_id : String?
        # Instructions merged ahead of every Responses turn's preamble, when
        # the gateway expects some.
        getter instructions : String?
        # The caller identity, when the gateway requires one.
        getter identity : Wire::CallerIdentity?
        # Responses instruction placement override. Nil uses the dialect's.
        getter system_instructions : SystemInstructionsPlacement?

        def initialize(
          @api_key : Crig::Wire::Secret = Crig::Wire::Secret.new,
          @base_url : String = "",
          @dialect : Wire::Dialect = Wire::Dialects::OPENAI,
          @route_override : Wire::Route? = nil,
          @api_version : String? = nil,
          @audio_api_version : String? = nil,
          @auth : Wire::Auth = Wire::Auth::Bearer,
          @sub_route : Wire::SubRoute? = nil,
          @account_id : String? = nil,
          @instructions : String? = nil,
          @identity : Wire::CallerIdentity? = nil,
          @system_instructions : SystemInstructionsPlacement? = nil,
        )
        end

        # Official OpenAI, with `api_key`.
        def self.new(api_key : String) : self
          with_key(Wire::Dialects::OPENAI, api_key)
        end

        # `dialect` with `api_key`, at the dialect's default base URL and with
        # the instructions and caller identity its gateway expects, if any.
        def self.with_key(dialect : Wire::Dialect, api_key : String | Crig::Wire::Secret) : self
          quirks = dialect.quirks
          secret = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          # A vendor whose host follows its token (Copilot) chooses the endpoint
          # here; a caller's own base URL is what `with_base_url` states, and it
          # wins over this.
          endpoint = quirks.hooks.try(&.default_endpoint).try(&.call(secret.expose))
          new(
            api_key: secret,
            base_url: endpoint || dialect.base_url,
            dialect: dialect,
            # Azure deployment URLs require an explicit API version.
            api_version: quirks.routing.azure_deployment? ? Wire::Dialects::AZURE_DEFAULT_API_VERSION : nil,
            auth: quirks.auth,
            instructions: quirks.default_instructions,
            identity: resolve_default_identity(quirks),
          )
        end

        # `dialect` with the credential it accepts through its
        # [`Wire::AuthAlternative`], sent with that alternative's header.
        #
        # Azure's account key and its Entra bearer token are both credentials
        # for the same account but go out under different headers, so which
        # one is held is recorded rather than guessed from the value.
        def self.with_alternate_key(dialect : Wire::Dialect, api_key : String | Crig::Wire::Secret) : self
          config = with_key(dialect, api_key)
          alternative = dialect.alternate_auth
          return config.with_auth(alternative.auth) if alternative

          config
        end

        # Read `OPENAI_API_KEY` and the optional `OPENAI_BASE_URL` override.
        def self.from_env : self
          from_env_with(Wire::Dialects::OPENAI)
        end

        # `dialect` from its own `api_key_env` and `base_url_env` (or the
        # alias its quirks name), plus whatever else its gateway reads: the
        # account id, the default instructions and the caller identity.
        def self.from_env_with(dialect : Wire::Dialect) : self
          credential, auth = credential_from_env(dialect)
          from_env_with_credential(dialect, credential, auth)
        end

        # The credential `dialect` reads from the environment, and how it is
        # sent. Alternative credentials require their own header policy; the
        # primary is preferred.
        def self.credential_from_env(dialect : Wire::Dialect) : {String, Wire::Auth}
          if alternative = dialect.alternate_auth
            if api_key = Crig::Client.env_optional(dialect.api_key_env)
              {api_key, dialect.quirks.auth}
            elsif api_key = Crig::Client.env_optional(alternative.api_key_env)
              {api_key, alternative.auth}
            else
              raise Crig::Client::ProviderClientError.environment_variable(
                dialect.api_key_env,
                "either `#{dialect.api_key_env}` or `#{alternative.api_key_env}` must be set",
              )
            end
          else
            api_key = Crig::Client.env_optional(dialect.api_key_env) || raise(
              Crig::Client::ProviderClientError.environment_variable(dialect.api_key_env, "not set")
            )
            {api_key, dialect.quirks.auth}
          end
        end

        # [`#from_env_with`] with the credential already read.
        def self.from_env_with_credential(
          dialect : Wire::Dialect,
          api_key : String,
          auth : Wire::Auth,
        ) : self
          config = with_key(dialect, api_key).with_auth(auth)
          config = apply_base_url_override(dialect, config)
          config = apply_api_versions(dialect, config)
          config = apply_gateway_settings(dialect, config)
          apply_identity_override(dialect, config)
        end

        private def self.apply_base_url_override(dialect : Wire::Dialect, config : self) : self
          quirks = dialect.quirks
          {dialect.base_url_env, quirks.base_url_env_alias}.each do |name|
            next unless name

            if base_url = Crig::Client.env_optional(name)
              return config.with_base_url(base_url)
            end
          end
          config
        end

        private def self.apply_api_versions(dialect : Wire::Dialect, config : self) : self
          return config unless dialect.quirks.routing.azure_deployment?

          api_version = Crig::Client.env_optional(Wire::Dialects::AZURE_API_VERSION_ENV) || raise(
            Crig::Client::ProviderClientError.environment_variable(
              Wire::Dialects::AZURE_API_VERSION_ENV,
              "every Azure route carries it and there is no default that would not address the wrong API",
            )
          )
          config.with_api_version(api_version).with_audio_api_version(
            Crig::Client.env_optional(Wire::Dialects::AZURE_AUDIO_API_VERSION_ENV) || Wire::Dialects::AZURE_DEFAULT_AUDIO_API_VERSION
          )
        end

        private def self.apply_gateway_settings(dialect : Wire::Dialect, config : self) : self
          quirks = dialect.quirks
          if (name = quirks.account_id_env) && (account_id = Crig::Client.env_optional(name))
            config = config.with_account_id(account_id)
          end
          if (name = quirks.instructions_env) && (instructions = Crig::Client.env_optional(name)) && !instructions.strip.empty?
            config = config.with_instructions(instructions)
          end
          config
        end

        private def self.apply_identity_override(dialect : Wire::Dialect, config : self) : self
          identity = dialect.quirks.identity
          resolved = config.identity
          return config unless identity && resolved

          if (originator = Crig::Client.env_optional(identity.originator_env)) && !originator.empty?
            resolved = Wire::CallerIdentity.new(
              originator,
              Wire::CallerIdentity.default_user_agent(originator),
            )
          end
          if (user_agent = Crig::Client.env_optional(identity.user_agent_env)) && !user_agent.empty?
            resolved = Wire::CallerIdentity.new(resolved.originator, user_agent)
          end
          config.with_identity(resolved)
        end

        private def self.resolve_default_identity(quirks : Wire::Quirks) : Wire::CallerIdentity?
          identity = quirks.identity
          return unless identity

          Wire::CallerIdentity.new(
            identity.originator,
            Wire::CallerIdentity.default_user_agent(identity.originator),
          )
        end

        # Point this configuration at another dialect: the same credential,
        # with everything else at that dialect's defaults.
        def with_dialect(dialect : Wire::Dialect) : self
          self.class.with_key(dialect, @api_key)
        end

        # Re-supply the credential a reloaded configuration no longer carries,
        # keeping every other setting — the counterpart of Anthropic's and
        # Gemini's `with_api_key`.
        def with_api_key(api_key : String | Crig::Wire::Secret) : self
          secret = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          copy(api_key: secret)
        end

        # Route through a Hugging Face sub-provider.
        def with_sub_route(sub_route : Wire::SubRoute) : self
          copy(sub_route: sub_route)
        end

        # Send the credential with `auth`'s header.
        def with_auth(auth : Wire::Auth) : self
          copy(auth: auth)
        end

        # Override the base URL.
        def with_base_url(base_url : String) : self
          copy(base_url: base_url)
        end

        # Set Azure's `api-version`.
        def with_api_version(api_version : String) : self
          copy(api_version: api_version)
        end

        # Set the `api-version` Azure's speech endpoint is versioned by.
        def with_audio_api_version(api_version : String) : self
          copy(audio_api_version: api_version)
        end

        # Name the account the credential belongs to (`ChatGPT-Account-Id`).
        def with_account_id(account_id : String) : self
          copy(account_id: account_id)
        end

        # Merge these instructions ahead of every Responses turn's preamble.
        def with_instructions(instructions : String) : self
          copy(instructions: instructions)
        end

        # Clear the gateway's default instructions, for a client built without
        # them. A dialect that expects some sends none.
        def without_instructions : self
          copy(instructions: nil)
        end

        # The caller identity every request carries, when the gateway asks for
        # one. Upstream resolves it from the environment; the port's provider
        # clients keep the caller explicit, so they hand it over here.
        def with_identity(identity : Wire::CallerIdentity) : self
          copy(identity: identity)
        end

        # Put Rig's system instructions somewhere other than the dialect's
        # default placement, for every Responses wire this configuration
        # builds.
        def with_system_instructions_placement(placement : SystemInstructionsPlacement) : self
          copy(system_instructions: placement)
        end

        # Send Rig's system instructions as `system` messages in `input`, for
        # a backend that rejects or ignores top-level `instructions`.
        def with_system_instructions_as_messages : self
          with_system_instructions_placement(SystemInstructionsPlacement::InputSystemMessages)
        end

        # Where a Responses wire built from this configuration puts Rig's
        # system instructions: the dialect's placement unless
        # [`#with_system_instructions_placement`] chose another.
        def system_instructions_placement : SystemInstructionsPlacement
          @system_instructions || @dialect.quirks.responses.system_instructions
        end

        # Override dialect and model-specific routing for
        # [`#completion`].
        def with_route(route : Wire::Route) : self
          copy(route_override: route)
        end

        # The configured route or the dialect's static default.
        def completion_route : Wire::Route
          @route_override || @dialect.quirks.completion_route
        end

        # Connect this dialect to the shared native HTTP client.
        def client : CompletionsClient
          CompletionsClient.new(self)
        end

        # The completion wire for `model` on this configuration's route: the
        # configuration's own `route` override, else the dialect's
        # `model_route` hook, else its static
        # [`#completion_route`].
        #
        # Upstream returns one wire over a chat/Responses choice; the port's
        # option setters no-op on the route they do not belong to, so a host
        # never branches on the route to reach them.
        def completion(model : String) : Wire::OpenAiWire
          Wire::OpenAiWire.new(self, model)
        end

        # The Responses wire for `model`. It holds this configuration, so every
        # endpoint fact — the contract, the path, the headers, the instruction
        # placement — is the dialect's, and a stored configuration rebuilds the
        # same wire.
        def responses(model : String) : Responses
          Responses.new(
            self,
            model,
            strict_tools: @dialect.quirks.responses.strict_tools_by_default?,
            system_instructions: system_instructions_placement,
          )
        end

        # The chat-completions wire for `model`, whatever the dialect's
        # completion route. It holds this configuration, so every endpoint fact
        # — the quirks, the path, the credential header, the request-id header,
        # the sub-route and Azure's deployment routing — is the dialect's, and a
        # stored configuration rebuilds the same wire.
        def chat(model : String) : Wire::Chat::ChatWire
          Wire::Chat::ChatWire.new(self, model)
        end

        # The embeddings wire for `model` (upstream `OpenAIConfig::embedding`):
        # `ndims` is the width the caller asked for, or nil to take the
        # model's documented default.
        def embedding(model : String, ndims : Int32? = nil) : Wire::Embeddings
          Wire::Embeddings.new(self, model, ndims)
        end

        # The model-listing wire (upstream `OpenAIConfig::models`).
        def models : Wire::Models
          Wire::Models.new(self)
        end

        # Resolve `path` against the base URL, applying Azure's
        # deployment-in-URL routing when the dialect uses it.
        def uri(path : String, model : String? = nil) : String
          uri_versioned(path, model, @api_version)
        end

        # [`#uri`] with an explicit `api-version`, for the one endpoint Azure
        # versions separately (speech).
        private def uri_versioned(path : String, model : String?, api_version : String?) : String
          if @dialect.quirks.routing.azure_deployment? && (deployment = model)
            "#{@base_url.rstrip('/')}/openai/deployments/#{deployment.lstrip('/')}" \
            "#{path}?api-version=#{api_version || ""}"
          else
            "#{base(path)}#{path}"
          end
        end

        # The `api-version` Azure's speech endpoint is versioned by (upstream
        # `OpenAIConfig::speech_api_version`): its own when the configuration
        # names one, else the general one.
        def speech_api_version : String?
          @audio_api_version || @api_version
        end

        # The speech endpoint's URL for `model` (upstream's `uri_versioned`
        # call in `Speech::encode`): the deployment routing applies, and the
        # version is the speech endpoint's own.
        def speech_uri(path : String, model : String? = nil) : String
          uri_versioned(path, deployment(model), speech_api_version)
        end

        # Resolve a fixed or model-addressed modality URL.
        #
        # Raises when the selected sub-route does not serve model-routed
        # endpoints; upstream returns the same message as an error value.
        def modality_uri(endpoint : String, fixed : String, model : String) : String
          return uri(fixed, deployment(model)) unless @dialect.quirks.model_is_modality_path?

          route = sub_route_or_default
          unless route.serves_model_routed_endpoints?
            raise Crig::Client::ProviderClientError.invalid_configuration(
              "#{endpoint} endpoint is not supported yet for #{route}"
            )
          end
          "#{@base_url.rstrip('/')}/#{model.lstrip('/')}"
        end

        # Whether this dialect offers a credential check that does not consume
        # tokens. A dialect without one (a token exchange, say) refuses the
        # request rather than spending tokens on it.
        def verify? : Bool
          !@dialect.quirks.verify_path.empty?
        end

        # The credential-check URL, or nil when the dialect offers none.
        def verify_uri : String?
          return if @dialect.quirks.verify_path.empty?

          uri(@dialect.quirks.verify_path)
        end

        # The credential-check wire (upstream `OpenAIConfig::verify`): a `GET`
        # whose status is the verdict.
        def verify : Wire::Verify
          Wire::Verify.new(self)
        end

        # The reranking wire for `model` (upstream `OpenAIConfig::rerank`).
        def rerank(model : String) : Wire::Rerank
          Wire::Rerank.new(self, model)
        end

        # The transcription wire for `model` (upstream
        # `OpenAIConfig::transcription`).
        def transcription(model : String) : Wire::Transcriptions
          Wire::Transcriptions.new(self, model)
        end

        # The image-generation wire for `model` (upstream
        # `OpenAIConfig::image_generation`).
        def image_generation(model : String) : Wire::Images
          Wire::Images.new(self, model)
        end

        # The speech wire for `model` (upstream
        # `OpenAIConfig::audio_generation`).
        def audio_generation(model : String) : Wire::Speech
          Wire::Speech.new(self, model)
        end

        # Whether this dialect offers a reranking endpoint.
        def rerank? : Bool
          !@dialect.quirks.rerank_path.empty?
        end

        # The rerank path, or nil when the dialect offers none.
        def rerank_path : String?
          path = @dialect.quirks.rerank_path
          path unless path.empty?
        end

        # `nil` for Azure's deployment routing, which addresses the model in
        # the URL; every other dialect sends it in the body.
        private def deployment(model : String) : String?
          @dialect.quirks.routing.azure_deployment? ? model : nil
        end

        # The sub-provider the Hugging Face router forwards to; nil on the
        # configuration means the router's own default.
        private def sub_route_or_default : Wire::SubRoute
          @sub_route || Wire::SubRoute.default
        end

        # The credential header, or none when an optional key is absent.
        def authenticate : Hash(String, String)
          headers = {} of String => String
          case @auth
          in .bearer?
            headers["Authorization"] = "Bearer #{@api_key.expose}"
          in .optional_bearer?
            headers["Authorization"] = "Bearer #{@api_key.expose}" unless @api_key.empty?
          in .api_key_header?
            headers["api-key"] = @api_key.expose
          end
          headers
        end

        # Authentication, the configured identity and account, and the
        # per-request session correlator, as the headers a request carries.
        #
        # Prefer building the wire per request, as upstream's encoder asks for
        # these once per turn: the session correlator must be fresh each time.
        def headers : Hash(String, String)
          result = authenticate
          if identity = @identity
            result["originator"] = identity.originator
            result["user-agent"] = identity.user_agent
          end
          if (identity = @dialect.quirks.identity) && identity.session_ids?
            result["session_id"] = Random::Secure.hex(10)
          end
          if account = @account_id
            result["ChatGPT-Account-Id"] = account
          end
          result
        end

        # The headers a completion request carries: the shared authentication
        # and identity step, then the dialect's completion envelope (upstream
        # `OpenAIConfig::completion_headers`). A hook runs after authentication,
        # so it may replace the credential header rather than add a second one.
        #
        # A header the map refuses raises `ArgumentError`; upstream returns the
        # builder error when the encoder finishes the request, so this reports
        # it as an `EncodeError` at the same point.
        def completion_headers(
          request : Crig::Completion::Request::CompletionRequest,
          headers : HTTP::Headers,
        ) : Nil
          self.headers.each { |name, value| headers[name] = value }
          if envelope = @dialect.quirks.hooks.try(&.completion_envelope)
            envelope.call(self, request, headers)
          end
        rescue error : ArgumentError
          raise Crig::EncodeError.request("invalid completion header: #{error.message}")
        end

        # Stamp the dialect's modality envelope onto a finished modality
        # request (upstream `modality::encoded`): embeddings, listing,
        # verification, transcription, images and speech. It runs after shared
        # authentication, so a hook may replace the credential header.
        def apply_modality_envelope(request : HTTP::Request) : Nil
          if envelope = @dialect.quirks.hooks.try(&.modality_envelope)
            envelope.call(self, request)
          end
        rescue error : ArgumentError
          raise Crig::EncodeError.request("invalid modality header: #{error.message}")
        end

        # The stored form: no credential, the dialect by name, and only the
        # fields that differ from a dialect's defaults.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("api_key", @api_key)
            json.field("base_url", @base_url)
            json.field("dialect", @dialect)
            json.field("route", @route_override) if @route_override
            json.field("api_version", @api_version) if @api_version
            json.field("audio_api_version", @audio_api_version) if @audio_api_version
            json.field("auth", @auth)
            write_sub_route(json) if @sub_route
            json.field("account_id", @account_id) if @account_id
            json.field("instructions", @instructions) if @instructions
            json.field("identity", @identity) if @identity
            if placement = @system_instructions
              json.field("system_instructions", OpenAIConfig.placement_name(placement))
            end
          end
        end

        # The configuration a stored document describes, or an error naming
        # the field this build does not model.
        def self.from_json(string : String) : self
          from_json_value(JSON.parse(string))
        end

        def self.from_json_value(value : JSON::Any) : self
          object = value.as_h
          object.each_key do |key|
            next if FIELDS.includes?(key)

            raise ArgumentError.new("unknown field `#{key}` in a stored OpenAI configuration")
          end

          new(
            api_key: read_secret(object["api_key"]),
            base_url: object["base_url"].as_s,
            dialect: Wire::Dialect.from_json_value(object["dialect"]),
            route_override: object["route"]?.try { |route| parse_route(route.as_s) },
            api_version: object["api_version"]?.try(&.as_s),
            audio_api_version: object["audio_api_version"]?.try(&.as_s),
            auth: object["auth"]?.try { |auth| parse_auth(auth.as_s) } || Wire::Auth::Bearer,
            sub_route: object["sub_route"]?.try { |route| parse_sub_route(route) },
            account_id: object["account_id"]?.try(&.as_s),
            instructions: object["instructions"]?.try(&.as_s),
            identity: object["identity"]?.try { |identity| Wire::CallerIdentity.from_json_value(identity) },
            system_instructions: object["system_instructions"]?.try { |placement| parse_placement(placement.as_s) },
          )
        end

        private def self.read_secret(value : JSON::Any) : Crig::Wire::Secret
          text = value.as_s
          Crig::Wire::Secret.new(text == Crig::Wire::Secret::REDACTED ? "" : text)
        end

        private def self.parse_route(name : String) : Wire::Route
          Wire::Route.parse?(name) || raise ArgumentError.new("unknown completion route `#{name}`")
        end

        private def self.parse_auth(name : String) : Wire::Auth
          Wire::Auth.parse?(name) || raise ArgumentError.new("unknown credential header policy `#{name}`")
        end

        # The wire name a placement is stored as (upstream `snake_case`).
        def self.placement_name(placement : SystemInstructionsPlacement) : String
          case placement
          in .instructions?          then "instructions"
          in .all_instructions?      then "all_instructions"
          in .input_system_messages? then "input_system_messages"
          end
        end

        def self.parse_placement(name : String) : SystemInstructionsPlacement
          case name
          when "instructions"          then SystemInstructionsPlacement::Instructions
          when "all_instructions"      then SystemInstructionsPlacement::AllInstructions
          when "input_system_messages" then SystemInstructionsPlacement::InputSystemMessages
          else
            raise ArgumentError.new("unknown system instruction placement `#{name}`")
          end
        end

        # A stored sub-route: a named backend by name, or `{"Custom": slug}`.
        def self.parse_sub_route(value : JSON::Any) : Wire::SubRoute
          if name = value.as_s?
            case name
            when "HFInference" then return Wire::SubRoute.hf_inference
            when "Together"    then return Wire::SubRoute.together
            when "SambaNova"   then return Wire::SubRoute.sambanova
            when "Fireworks"   then return Wire::SubRoute.fireworks
            when "Hyperbolic"  then return Wire::SubRoute.hyperbolic
            when "Nebius"      then return Wire::SubRoute.nebius
            when "Novita"      then return Wire::SubRoute.novita
            else
              raise ArgumentError.new("unknown sub-route `#{name}`")
            end
          end

          object = value.as_h
          custom = object["Custom"]?
          return Wire::SubRoute.custom(custom.as_s) if custom

          raise ArgumentError.new("a sub-route is stored by name")
        end

        private def write_sub_route(json : JSON::Builder) : Nil
          route = sub_route_or_default
          if route.kind.custom?
            json.field("sub_route") do
              json.object do
                json.field("Custom", route.custom_route || "")
              end
            end
          else
            json.field("sub_route", route.kind.to_s)
          end
        end

        private def base(path : String) : String
          base = @base_url.rstrip('/')
          return base unless @dialect.quirks.root_relative_routes.includes?(path)

          base.ends_with?("/v1") ? base[0..-4] : base
        end

        protected def copy(
          api_key : Crig::Wire::Secret = @api_key,
          base_url : String = @base_url,
          dialect : Wire::Dialect = @dialect,
          route_override : Wire::Route? = @route_override,
          api_version : String? = @api_version,
          audio_api_version : String? = @audio_api_version,
          auth : Wire::Auth = @auth,
          sub_route : Wire::SubRoute? = @sub_route,
          account_id : String? = @account_id,
          instructions : String? = @instructions,
          identity : Wire::CallerIdentity? = @identity,
          system_instructions : SystemInstructionsPlacement? = @system_instructions,
        ) : self
          self.class.new(
            api_key: api_key,
            base_url: base_url,
            dialect: dialect,
            route_override: route_override,
            api_version: api_version,
            audio_api_version: audio_api_version,
            auth: auth,
            sub_route: sub_route,
            account_id: account_id,
            instructions: instructions,
            identity: identity,
            system_instructions: system_instructions,
          )
        end
      end
    end
  end
end
