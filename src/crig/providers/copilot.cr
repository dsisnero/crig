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
        getter base_url : String
        property device_code_handler : Proc(OAuth::DeviceCodePrompt, Nil)?
        property api_key_file : String?

        def initialize(
          access_token : (String | Crig::Wire::Secret)? = nil,
          @base_url : String = GITHUB_COPILOT_API_BASE_URL,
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
      struct Client
        getter base_url : String
        getter secret : Crig::Wire::Secret

        def initialize(
          access_token : String | Crig::Wire::Secret,
          base_url : String = GITHUB_COPILOT_API_BASE_URL,
        )
          secret = access_token.is_a?(Crig::Wire::Secret) ? access_token : Crig::Wire::Secret.from(access_token)
          resolved = base_url == GITHUB_COPILOT_API_BASE_URL ? self.class.base_url_from_token(secret.expose) || base_url : base_url
          @secret = secret
          @base_url = resolved
        end

        # The credential itself, for the editor envelope and the wire.
        def access_token : String
          @secret.expose
        end

        def self.base_url_from_token(token : String) : String?
          Crig::Providers::Copilot.base_url_from_token(token)
        end

        def self.builder : CopilotBuilder
          CopilotBuilder.new
        end

        def self.from_env : self
          token = Crig::Client.env_optional("GITHUB_TOKEN") || Crig::Client.env_optional("GITHUB_COPILOT_ACCESS_TOKEN") ||
                  Crig::Client.env_required("GITHUB_COPILOT_TOKEN")
          # Upstream's dialect names `COPILOT_BASE_URL` as an alias of the
          # primary variable (`base_url_env_alias`); the first nonblank wins.
          base_url = Crig::Client.env_optional("GITHUB_COPILOT_API_BASE") || Crig::Client.env_optional("COPILOT_BASE_URL") ||
                     GITHUB_COPILOT_API_BASE_URL
          new(token, base_url)
        end

        def self.from_val(token : String) : self
          new(token)
        end

        # Trigger the OAuth device-code flow. Resolves when user authorizes.
        def oauth_authenticate(authenticator : OAuth::Authenticator) : Nil
          context = authenticator.auth_context
          @secret = context.access_token
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # This client as the storable OpenAI configuration its wires are built
        # from: the Copilot dialect, the session token as the credential, and
        # the token-derived endpoint the client resolved.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig
            .with_key(Crig::Providers::OpenAI::Wire::Dialects::COPILOT, @secret)
            .with_base_url(@base_url)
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
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end

      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String
        getter intent : Intent
        # Whether tool schemas are sanitized for strict mode on the Chat route
        # (upstream `CopilotWire::with_strict_tools`; the Responses route's
        # dialect already asks for it).
        getter? strict_tools : Bool
        # Whether tool-result content serializes as arrays on the Chat route
        # (upstream `CopilotWire::with_tool_result_array_content`).
        getter? tool_result_array_content : Bool

        def initialize(
          @client : Client,
          @model : String,
          @intent : Intent = Intent::Panel,
          @strict_tools : Bool = false,
          @tool_result_array_content : Bool = false,
        )
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def with_intent(intent : Intent) : self
          self.class.new(@client, @model, intent, @strict_tools, @tool_result_array_content)
        end

        def with_panel_intent : self
          with_intent(Intent::Panel)
        end

        def with_edits_intent : self
          with_intent(Intent::Edits)
        end

        # Sanitize tool schemas for strict mode on the Chat route (upstream
        # `CopilotWire::with_strict_tools`).
        def with_strict_tools : self
          self.class.new(@client, @model, @intent, true, @tool_result_array_content)
        end

        # Serialize tool-result content as arrays on the Chat route (upstream
        # `CopilotWire::with_tool_result_array_content`); the Responses route
        # has one content encoding, so the flag does not reach it.
        def with_tool_result_array_content : self
          self.class.new(@client, @model, @intent, @strict_tools, true)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("copilot", @model, request.preamble, nil)

          result = if codex_model?
                     completion_responses(request)
                   else
                     completion_chat(request)
                   end
          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(result))
          span.record_token_usage(result.usage)
          span.end_span
          result
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          if codex_model?
            stream_responses(request)
          else
            stream_chat(request)
          end
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end

        # Whether this model answers on `/responses` (upstream
        # `wire::routes_through_responses`): a codex-named model does, whether or
        # not this build lists it.
        private def codex_model? : Bool
          Crig::Providers::Copilot.routes_through_responses(@model)
        end

        # Copilot's Chat half drives the v0.43 wire (upstream #2538). Upstream's
        # `providers::copilot::wire::DIALECT` is a `Dialect::gateway` whose chat
        # rules are the baseline `Quirks::openai()` — its `hooks`, empty
        # `verify_path`, embedding quirks and Responses quirks are not chat
        # rules — so the wire takes `Quirks.compatible`. The one provider
        # difference is the editor-identity envelope, built per request because
        # `x-request-id` is minted there, and the reply's `x-request-id` is the
        # transport request id a refusal keeps.
        private def completion_chat(request : Crig::Completion::Request::CompletionRequest)
          wire_model(request).call(request)
        end

        private def completion_responses(request : Crig::Completion::Request::CompletionRequest)
          payload = Crig::Providers::OpenAI::CompletionRequest.new(
            model: @model,
            input: Crig::OneOrMany(Crig::Providers::OpenAI::InputItem).many(build_responses_input(request)),
            tools: request.tools.map { |tool| Crig::Providers::OpenAI::ResponsesToolDefinition.from_tool_definition(tool) },
          )
          response = @client.post_json(
            "/responses",
            payload.to_json_value.to_json,
            intent: @intent,
            initiator: Copilot.request_initiator(request),
            has_vision: Copilot.request_has_vision(request),
          )
          text = response.body
          unless response.success?
            # The reply is preserved as the unified failure (upstream
            # `ProviderError::ProviderResponse`): the editor envelope's
            # `x-request-id` is the transport request id a refusal keeps.
            raise Crig::ProviderError
              .from_http_response(response.status_code, text)
              .with_provider_request_id(response.headers["x-request-id"]?)
              .with_response_headers(response.headers)
          end

          Crig::Providers::OpenAI::CompletionResponsePayload.from_json(text).to_completion_response("copilot")
        end

        private def stream_chat(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model(request).stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        # The wire this model's Chat half drives: the configuration the client
        # states (its dialect and endpoint), with the editor-identity envelope
        # stamped on top. The headers are built per request because
        # `x-request-id` is minted there, and the reply's own `x-request-id` is
        # the transport request id a refusal keeps. Upstream hands the same
        # envelope through `encode_with_headers`'s closure, which keeps it out
        # of the stored wire.
        private def wire_model(request : Crig::Completion::Request::CompletionRequest) : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = @client.config.chat(@model)
          wire = wire.with_strict_tools if @strict_tools
          wire = wire.with_tool_result_array_content if @tool_result_array_content
          wire = wire.with_headers(
            Copilot.default_headers(
              @client.access_token,
              Copilot.request_initiator(request),
              Copilot.request_has_vision(request),
              @intent,
            )
          )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        private def stream_responses(request : Crig::Completion::Request::CompletionRequest)
          payload = Crig::Providers::OpenAI::CompletionRequest.new(
            model: @model,
            input: Crig::OneOrMany(Crig::Providers::OpenAI::InputItem).many(build_responses_input(request)),
            tools: request.tools.map { |tool| Crig::Providers::OpenAI::ResponsesToolDefinition.from_tool_definition(tool) },
            stream: true,
          )
          response = @client.post_json(
            "/responses",
            payload.to_json_value.to_json,
            intent: @intent,
            initiator: Copilot.request_initiator(request),
            has_vision: Copilot.request_has_vision(request),
            accept: "text/event-stream",
          )
          text = response.body
          unless response.success?
            # The streamed half preserves the same reply: a failed SSE request
            # keeps its status, body, headers and request id.
            raise Crig::ProviderError
              .from_http_response(response.status_code, text)
              .with_provider_request_id(response.headers["x-request-id"]?)
              .with_response_headers(response.headers)
          end

          raw_choices = parse_responses_stream(text, response.headers["x-request-id"]?)
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse).stream_raw_choices(raw_choices)
        end

        private def build_responses_input(request : Crig::Completion::Request::CompletionRequest) : Array(Crig::Providers::OpenAI::InputItem)
          items = [] of Crig::Providers::OpenAI::InputItem
          if preamble = request.preamble
            items << Crig::Providers::OpenAI::InputItem.system_message(preamble)
          end
          request.chat_history.each do |msg|
            items.concat(Crig::Providers::OpenAI::InputItem.from_completion_message(msg))
          end
          items
        end

        private def parse_responses_stream(text : String, provider_request_id : String? = nil) : Array(Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse))
          raw_choices = [] of Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse)
          usage = Crig::Completion::Usage.new

          text.each_line do |line|
            next unless line.starts_with?("data: ")
            data = line.lchop("data: ").strip
            next if data.empty? || data == "[DONE]"

            chunk = JSON.parse(data)
            if chunk["type"]?.try(&.as_s) == "response.output_text.delta"
              delta = chunk["delta"]?.try(&.as_s) || ""
              raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).message(delta)
            elsif response = chunk["response"]?
              if u = response["usage"]?
                usage = Crig::Completion::Usage.new(
                  input_tokens: u["input_tokens"]?.try(&.as_i64) || 0_i64,
                  output_tokens: u["output_tokens"]?.try(&.as_i64) || 0_i64,
                  total_tokens: u["total_tokens"]?.try(&.as_i64) || 0_i64,
                )
              end
            end
          end

          raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).final_response(
            Crig::Client::FinalCompletionResponse.new(usage, provider_request_id),
          )
          raw_choices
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
