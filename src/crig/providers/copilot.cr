require "./copilot/config"
require "./copilot/wire"
require "./copilot/completion_model"
require "http/client"
require "./copilot/oauth"
require "./copilot/models"

module Crig
  module Providers
    module Copilot
      GITHUB_COPILOT_API_BASE_URL = "https://api.githubcopilot.com"

      # The endpoint a Copilot session token names (upstream
      # `providers::copilot::base_url_from_token`): its `proxy-ep=` segment, and
      # only a GitHub Copilot service host over HTTPS. A token that names none
      # leaves the caller's base URL in place.
      def self.base_url_from_token(token : String) : String?
        proxy_endpoint = token.split(';').find(&.starts_with?("proxy-ep=")).try(&.lchop("proxy-ep="))
        return unless proxy_endpoint

        host = proxy_endpoint.lchop("https://")
        valid_proxy_host = host.starts_with?("proxy.") && host.ends_with?(".githubcopilot.com") && !host.includes?('/')
        return unless valid_proxy_host

        "https://api.#{host.lchop("proxy.")}"
      end

      # Whether `model` answers on `/responses` (upstream
      # `providers/copilot/wire.rs`'s `routes_through_responses`): a
      # codex-named model does, whether or not this build lists it. The
      # dialect's `model_route` hook and the completion model's own route
      # choice are the same rule.
      def self.routes_through_responses(model : String) : Bool
        model.downcase.includes?("codex")
      end

      GPT_4                  = "gpt-4"
      GPT_4O                 = "gpt-4o"
      GPT_4O_MINI            = "gpt-4o-mini"
      GPT_4_1                = "gpt-4.1"
      GPT_4_1_MINI           = "gpt-4.1-mini"
      GPT_4_1_NANO           = "gpt-4.1-nano"
      GPT_5_3_CODEX          = "gpt-5.3-codex"
      GPT_5_1_CODEX          = "gpt-5.1-codex"
      GPT_5_5                = "gpt-5.5"
      GPT_5_4                = "gpt-5.4"
      CLAUDE_SONNET_4        = "claude-sonnet-4"
      CLAUDE_SONNET_4_6      = "claude-sonnet-4.6"
      CLAUDE_OPUS_4_6        = "claude-opus-4.6"
      CLAUDE_OPUS_4_7        = "claude-opus-4.7"
      CLAUDE_3_5_SONNET      = "claude-3.5-sonnet"
      GEMINI_3_FLASH         = "gemini-3-flash-preview"
      GEMINI_3_1_PRO_FLASH   = "gemini-3.1-pro-preview"
      GEMINI_2_0_FLASH       = "gemini-2.0-flash-001"
      O3_MINI                = "o3-mini"
      TEXT_EMBEDDING_3_SMALL = "text-embedding-3-small"
      TEXT_EMBEDDING_3_LARGE = "text-embedding-3-large"
      TEXT_EMBEDDING_ADA_002 = "text-embedding-ada-002"

      EDITOR_PLUGIN_VERSION = "copilot-chat/0.35.0"
      USER_AGENT            = "GitHubCopilotChat/0.35.0"
      EDITOR_VERSION        = "vscode/1.107.0"
      API_VERSION           = "2025-04-01"

      enum Intent
        Panel
        Edits

        def to_header : String
          panel? ? "conversation-panel" : "conversation-edits"
        end

        # The name a stored wire states (upstream `#[serde(rename_all =
        # "snake_case")]`).
        def to_stored : String
          panel? ? "panel" : "edits"
        end

        def self.from_stored(value : String) : self
          value == "edits" ? Edits : Panel
        end
      end

      # Build the required editor-identity headers, including credentials,
      # request identity, and the intent the conversation declares
      # (upstream `default_headers`).
      def self.default_headers(
        api_key : String,
        initiator : String,
        has_vision : Bool,
        intent : Intent,
      ) : Hash(String, String)
        headers = {
          "Authorization"                       => "Bearer #{api_key}",
          "copilot-integration-id"              => "vscode-chat",
          "editor-version"                      => EDITOR_VERSION,
          "editor-plugin-version"               => EDITOR_PLUGIN_VERSION,
          "user-agent"                          => USER_AGENT,
          "openai-intent"                       => intent.to_header,
          "x-github-api-version"                => API_VERSION,
          "x-request-id"                        => Crig.generate_id,
          "x-vscode-user-agent-library-version" => "electron-fetch",
          "X-Initiator"                         => initiator,
        } of String => String
        headers["copilot-vision-request"] = "true" if has_vision
        headers
      end

      # The `X-Initiator` a request declares: `agent` once the turn contains
      # anything the model itself produced, `user` otherwise.
      def self.request_initiator(request : Crig::Completion::Request::CompletionRequest) : String
        request.chat_history.each do |message|
          case message.role
          when .assistant?
            return "agent"
          when .user?
            message.content.each do |item|
              if content = item.as?(Crig::Completion::UserContent)
                return "agent" if content.kind.tool_result?
              end
            end
          end
        end
        "user"
      end

      # Whether a request carries an image, which Copilot gates behind
      # `copilot-vision-request`.
      def self.request_has_vision(request : Crig::Completion::Request::CompletionRequest) : Bool
        request.chat_history.any? do |message|
          next false unless message.role.user?
          message.content.any? do |item|
            content = item.as?(Crig::Completion::UserContent)
            content ? content.kind.image? : false
          end
        end
      end

      struct CopilotBuilder
        # The session token, a `Wire::Secret?` so no rendering of the builder
        # states it.
        getter secret : Crig::Wire::Secret?
        getter base_url : String?
        property device_code_handler : Proc(OAuth::DeviceCodePrompt, Nil)?
        property api_key_file : String?

        def initialize(
          access_token : (String | Crig::Wire::Secret)? = nil,
          @base_url : String? = nil,
          @device_code_handler : Proc(OAuth::DeviceCodePrompt, Nil)? = nil,
          @api_key_file : String? = nil,
        )
          @secret = access_token.is_a?(String) ? Crig::Wire::Secret.from(access_token) : access_token
        end

        # The credential itself.
        def access_token : String?
          @secret.try(&.expose)
        end

        def access_token(token : String | Crig::Wire::Secret) : self
          self.class.new(token, @base_url, @device_code_handler, @api_key_file)
        end

        def base_url(url : String) : self
          self.class.new(@secret, url, @device_code_handler, @api_key_file)
        end

        def oauth : self
          self
        end

        def on_device_code(&handler : OAuth::DeviceCodePrompt -> Nil) : self
          @device_code_handler = handler
          self
        end

        def token_dir(path : String) : self
          @api_key_file = File.join(path, "copilot_api_key.json")
          self
        end

        def build : Client
          secret = @secret || raise "GITHUB_COPILOT_ACCESS_TOKEN not set"
          Client.new(secret, @base_url)
        end
      end

      # The Copilot client. The session token is a `Wire::Secret`, so no
      # rendering of the client states it; `access_token` and `secret` are the
      # accessors, and only the envelope (or the wire's configuration) reads
      # them.
      #
      # The client is a [`CopilotConfig`] on a transport (upstream
      # `client/copilot.rs`): every model it builds sends through the wire that
      # configuration names.
      struct Client
        # The stored configuration: the exchanged session token and the
        # endpoint every path resolves against.
        getter copilot : CopilotConfig

        def initialize(access_token : String | Crig::Wire::Secret, base_url : String? = nil)
          config = CopilotConfig.new(access_token)
          @copilot = base_url ? config.with_base_url(base_url) : config
        end

        private def initialize(@copilot : CopilotConfig)
        end

        def base_url : String
          @copilot.base_url
        end

        # The credential itself, for the editor envelope and the wire.
        def secret : Crig::Wire::Secret
          @copilot.api_key
        end

        def access_token : String
          @copilot.api_key.expose
        end

        def self.base_url_from_token(token : String) : String?
          Crig::Providers::Copilot.base_url_from_token(token)
        end

        def self.builder : CopilotBuilder
          CopilotBuilder.new
        end

        # The pin reads exchanged session keys; this does not perform OAuth.
        def self.from_env : self
          new(CopilotConfig.from_env)
        end

        def self.from_val(token : String) : self
          new(token)
        end

        # The signed-in client: the authenticator's exchanged context replaces
        # the credential, and its API base replaces the endpoint unless this
        # client's was set explicitly.
        def authenticate(authenticator : OAuth::Authenticator) : self
          context = authenticator.auth_context
          signed_in = CopilotConfig.from_auth(context)
          explicit = @copilot.base_url != CopilotConfig.new(@copilot.api_key).base_url
          self.class.new(explicit ? signed_in.with_base_url(@copilot.base_url) : signed_in)
        end

        # Trigger the OAuth device-code flow and keep the signed-in client.
        def oauth_authenticate(authenticator : OAuth::Authenticator) : Nil
          @copilot = authenticate(authenticator).copilot
        end

        # The completion model for `model`, on whichever route answers it.
        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, @copilot.completion(model))
        end

        # This client as the storable OpenAI configuration its wires are built
        # from: the Copilot dialect, the session token as the credential, and
        # the token-derived endpoint the client resolved.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          @copilot.openai
        end

        # The editor envelope every Copilot route carries. A non-conversational
        # request declares panel intent and a user initiator, as upstream's
        # modality hook does.
        def identity_headers : Hash(String, String)
          Copilot.default_headers(access_token, "user", false, Copilot::Intent::Panel)
        end

        # The catalogue wire: Copilot's own, because the reply names the vendor
        # behind each model and nests the modality under `capabilities.type`.
        def models_wire : Crig::Providers::Copilot::Models
          Crig::Providers::Copilot::Models.new(config, identity_headers)
        end

        def embedding_model(model : String) : EmbeddingModel
          EmbeddingModel.new(self, model)
        end

        def embedding_model_with_ndims(model : String, ndims : Int32) : EmbeddingModel
          EmbeddingModel.new(self, model, ndims)
        end

        def post_json(
          path : String,
          body : String,
          intent : Intent = Intent::Panel,
          initiator : String = "user",
          has_vision : Bool = false,
          accept : String = "application/json",
          headers : Hash(String, String) = {} of String => String,
        ) : HTTP::Client::Response
          all_headers = HTTP::Headers.new
          Copilot.default_headers(access_token, initiator, has_vision, intent).each do |key, value|
            all_headers[key] = value
          end
          all_headers["Content-Type"] = "application/json"
          all_headers["Accept"] = accept
          headers.each { |key, value| all_headers[key] = value }
          HTTP::Client.exec("POST", build_uri(path), headers: all_headers, body: body)
        end

        def build_uri(path : String) : String
          "#{base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end

      # Copilot's embeddings through the shared embeddings wire (upstream
      # `Copilot::embedding`): the dialect's model table resolves the width, the
      # operation pairs each vector with the document sent, and the editor
      # envelope travels as request headers.
      struct EmbeddingModel
        include Crig::Embeddings::EmbeddingModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String, @ndims : Int32 = 0)
        end

        # The dialect's batch limit (upstream `EmbeddingQuirks::max_documents`).
        def max_documents : Int32
          wire.describe.capabilities.max_documents
        end

        # The width the dialect's model table reports, so a caller learns the
        # vector size before asking for one.
        def ndims : Int32
          wire.describe.capabilities.ndims
        end

        def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
          embed_texts_with_usage(texts).embeddings
        end

        # Embed through the v0.43 embeddings wire: the wire encodes the request
        # the dialect accepts, the operation's fold pairs the reply's vectors
        # with the documents sent, and the driver writes its facts onto the
        # response.
        def embed_texts_with_usage(texts : Enumerable(String)) : Crig::Embeddings::EmbeddingResponse
          wire_model.call(texts.to_a)
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Embeddings,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        private def wire : Crig::Providers::OpenAI::Wire::Embeddings
          @client.config.embedding(@model, @ndims.zero? ? nil : @ndims)
            .with_headers(@client.identity_headers)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Copilot::CompletionModel)
        include Crig::EmbeddingsClient(Crig::Providers::Copilot::EmbeddingModel)
      end

      # Extension marker (upstream stores an Authenticator; Crystal handles auth via builder)
      struct CopilotExt
      end

      # Copilot-specific chat completion response (when not reusing OpenAI's directly)
      struct ChatCompletionResponse
        include JSON::Serializable

        getter id : String
        getter object : String?
        getter created : Int64?
        getter model : String
        @[JSON::Field(key: "system_fingerprint")]
        getter system_fingerprint : String?
        getter choices : Array(ChatChoice)
        getter usage : Crig::Providers::OpenAI::OpenAIUsage?

        def initialize(
          @id : String,
          @model : String,
          @choices : Array(ChatChoice),
          @object : String? = nil,
          @created : Int64? = nil,
          @usage : Crig::Providers::OpenAI::OpenAIUsage? = nil,
          @system_fingerprint : String? = nil,
        )
        end
      end

      struct ChatChoice
        include JSON::Serializable

        getter index : Int32
        getter message : Crig::Providers::OpenAI::Chat::Message
        getter logprobs : JSON::Any?
        @[JSON::Field(key: "finish_reason")]
        getter finish_reason : String?

        def initialize(
          @index : Int32,
          @message : Crig::Providers::OpenAI::Chat::Message,
          @logprobs : JSON::Any? = nil,
          @finish_reason : String? = nil,
        )
        end
      end

      struct ChatApiErrorResponse
        include JSON::Serializable

        getter message : String?
        getter error : String?

        def initialize(@message : String? = nil, @error : String? = nil)
        end

        def error_message : String
          @message || @error || "unknown error"
        end
      end

      # The catalogue, read through Copilot's own models wire (upstream
      # `Copilot::Models`): the reply names the vendor behind each model and
      # nests the modality under `capabilities.type`, which the shared listing
      # entry does not carry. The catalogue is one page, so no cursor follows,
      # and the editor envelope travels as request headers.
      struct CopilotModelLister
        include Crig::Client::ModelLister(Crig::Providers::Copilot::Client)

        getter client : Crig::Providers::Copilot::Client

        def initialize(@client : Crig::Providers::Copilot::Client)
        end

        def list_all : Crig::ModelList
          wire_model.list
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::Copilot::Models,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            @client.models_wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end
      end
    end
  end
end
