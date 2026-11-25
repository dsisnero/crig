require "./chatgpt/oauth"

module Crig
  module Providers
    module ChatGPT
      CHATGPT_API_BASE_URL = "https://chatgpt.com/backend-api/codex"

      # The provider name its wire reports (upstream
      # `providers/chatgpt/mod.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "chatgpt"

      DEFAULT_ORIGINATOR   = "rig"
      DEFAULT_INSTRUCTIONS = "You are ChatGPT, a helpful AI assistant."

      GPT_5_4             = "gpt-5.4"
      GPT_5_4_PRO         = "gpt-5.4-pro"
      GPT_5_3_CODEX       = "gpt-5.3-codex"
      GPT_5_3_CODEX_SPARK = "gpt-5.3-codex-spark"
      GPT_5_3_INSTANT     = "gpt-5.3-instant"
      GPT_5_3_CHAT_LATEST = "gpt-5.3-chat-latest"

      DEFAULT_USER_AGENT = "rig-crystal"

      enum AuthSource
        AccessToken
        OAuth
      end

      struct ChatGPTExt
        # The token, a `Wire::Secret?` so no rendering of the context states it
        # (upstream #2546).
        getter secret : Crig::Wire::Secret?
        getter account_id : String?
        getter auth_source : AuthSource
        getter default_instructions : String?
        getter originator : String
        getter user_agent : String

        def initialize(
          @auth_source : AuthSource = AuthSource::AccessToken,
          access_token : (String | Crig::Wire::Secret)? = nil,
          @account_id : String? = nil,
          @default_instructions : String? = DEFAULT_INSTRUCTIONS,
          @originator : String = DEFAULT_ORIGINATOR,
          @user_agent : String = DEFAULT_USER_AGENT,
        )
          @secret = access_token.is_a?(String) ? Crig::Wire::Secret.from(access_token) : access_token
        end

        # The credential itself, for the request that sends it.
        def access_token : String?
          @secret.try(&.expose)
        end
      end

      struct ChatGPTBuilder
        # The token, a `Wire::Secret?` so no rendering of the builder states it.
        getter secret : Crig::Wire::Secret?
        getter account_id : String?
        getter base_url : String
        getter default_instructions : String?
        getter originator : String
        getter user_agent : String?
        property device_code_handler : Proc(OAuth::DeviceCodePrompt, Nil)?
        property auth_file : String?

        def initialize(
          access_token : (String | Crig::Wire::Secret)? = nil,
          @account_id : String? = nil,
          @base_url : String = CHATGPT_API_BASE_URL,
          @default_instructions : String? = DEFAULT_INSTRUCTIONS,
          @originator : String = DEFAULT_ORIGINATOR,
          @user_agent : String? = nil,
        )
          @secret = access_token.is_a?(String) ? Crig::Wire::Secret.from(access_token) : access_token
        end

        # The credential itself.
        def access_token : String?
          @secret.try(&.expose)
        end

        def access_token(token : String | Crig::Wire::Secret) : self
          self.class.new(token, @account_id, @base_url, @default_instructions, @originator, @user_agent)
        end

        def account_id(id : String) : self
          self.class.new(@secret, id, @base_url, @default_instructions, @originator, @user_agent)
        end

        def base_url(url : String) : self
          self.class.new(@secret, @account_id, url, @default_instructions, @originator, @user_agent)
        end

        def default_instructions(instructions : String) : self
          self.class.new(@secret, @account_id, @base_url, instructions, @originator, @user_agent)
        end

        def originator(originator : String) : self
          self.class.new(@secret, @account_id, @base_url, @default_instructions, originator, @user_agent)
        end

        def user_agent(agent : String) : self
          self.class.new(@secret, @account_id, @base_url, @default_instructions, @originator, agent)
        end

        # Enable OAuth device-code authentication instead of access-token auth.
        def oauth : self
          self.class.new(@secret, @account_id, @base_url, @default_instructions, @originator, @user_agent)
        end

        # Set a callback for displaying the device code prompt to the user.
        def on_device_code(&handler : OAuth::DeviceCodePrompt -> Nil) : self
          @device_code_handler = handler
          self
        end

        def token_dir(path : String) : self
          @auth_file = File.join(path, "auth.json")
          self
        end

        def build : Client
          secret = @secret || raise "CHATGPT_ACCESS_TOKEN not set"
          client = Client.new(
            secret,
            @account_id,
            @base_url,
            @default_instructions,
            @originator,
            @user_agent || DEFAULT_USER_AGENT,
          )
          client
        end
      end

      # The ChatGPT client. The token is a `Wire::Secret`, so no rendering of the
      # client — or of its ext — states it; `access_token` and `secret` are the
      # accessors, and only the configuration the wire is built from reads them.
      struct Client
        getter account_id : String?
        getter base_url : String
        getter ext : ChatGPTExt
        getter secret : Crig::Wire::Secret

        def initialize(
          access_token : String | Crig::Wire::Secret,
          @account_id : String? = nil,
          @base_url : String = CHATGPT_API_BASE_URL,
          @default_instructions : String? = DEFAULT_INSTRUCTIONS,
          @originator : String = DEFAULT_ORIGINATOR,
          @user_agent : String = DEFAULT_USER_AGENT,
        )
          @secret = access_token.is_a?(Crig::Wire::Secret) ? access_token : Crig::Wire::Secret.from(access_token)
          @ext = ChatGPTExt.new(
            auth_source: AuthSource::AccessToken,
            access_token: @secret,
            account_id: @account_id,
            default_instructions: @default_instructions,
            originator: @originator,
            user_agent: @user_agent,
          )
        end

        # The credential itself, for the configuration the wire is built from.
        def access_token : String
          @secret.expose
        end

        def self.builder : ChatGPTBuilder
          ChatGPTBuilder.new
        end

        def self.from_env : self
          token = Crig::Client.env_required("CHATGPT_ACCESS_TOKEN")
          account_id = Crig::Client.env_optional("CHATGPT_ACCOUNT_ID")
          base_url = Crig::Client.env_optional("CHATGPT_API_BASE") || Crig::Client.env_optional("OPENAI_CHATGPT_API_BASE") || CHATGPT_API_BASE_URL
          new(token, account_id, base_url)
        end

        def self.from_val(token : String) : self
          new(token)
        end

        # Trigger the OAuth device-code flow. Resolves when user authorizes.
        def oauth_authenticate(authenticator : OAuth::Authenticator) : Nil
          context = authenticator.auth_context
          @secret = context.access_token
          @ext = ChatGPTExt.new(
            auth_source: AuthSource::AccessToken,
            access_token: @secret,
            account_id: context.account_id,
            default_instructions: @ext.default_instructions,
            originator: @ext.originator,
            user_agent: @ext.user_agent,
          )
          @account_id = context.account_id
        end

        def completion_model(model : String) : ResponsesCompletionModel
          ResponsesCompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the dialect, the credential, the account
        # the token belongs to, the gateway's instructions and the caller
        # identity. It is data a host may store, and the credential is never
        # written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          config = Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::CHATGPT,
            @secret,
          ).with_base_url(@base_url)
          if account = @account_id
            config = config.with_account_id(account)
          end
          if instructions = @ext.default_instructions
            config = config.with_instructions(instructions)
          else
            config = config.without_instructions
          end
          config.with_identity(
            Crig::Providers::OpenAI::Wire::CallerIdentity.new(@ext.originator, @ext.user_agent)
          )
        end
      end

      struct ResponsesCompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # A unary call goes through the Responses wire (upstream #2538): the
        # gateway answers every request with an event stream, so the wire folds
        # one, and the terminal `response.completed` object is the turn's raw.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("chatgpt", @model, request.preamble, nil)
          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          span.end_span
          response
        end

        # A streamed call goes through the same wire as a unary one: the
        # decoder assembles the turn's parts, and `WireChoices` presents them as
        # the legacy choice sequence with the folded turn as the terminal
        # record.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Responses,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            responses_wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        # The codex gateway's contract (upstream `CHATGPT` dialect): the turn and
        # its tools only, every system message lifted out of `input` into the
        # top-level `instructions`, the gateway's own instructions leading the
        # caller's, and the reasoning asked for because the gateway stores
        # nothing. The Responses wire owns those rules and the stream they are
        # answered with; the configuration the client produces states which
        # dialect it is.
        private def responses_wire : Crig::Providers::OpenAI::Responses
          @client.config.responses(@model)
        end
      end
    end
  end
end
