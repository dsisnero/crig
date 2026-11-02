require "http/client"
require "random/secure"
require "./chatgpt/oauth"

module Crig
  module Providers
    module ChatGPT
      CHATGPT_API_BASE_URL = "https://chatgpt.com/backend-api/codex"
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
        getter access_token : String?
        getter account_id : String?
        getter auth_source : AuthSource
        getter default_instructions : String?
        getter originator : String
        getter user_agent : String

        def initialize(
          @auth_source : AuthSource = AuthSource::AccessToken,
          @access_token : String? = nil,
          @account_id : String? = nil,
          @default_instructions : String? = DEFAULT_INSTRUCTIONS,
          @originator : String = DEFAULT_ORIGINATOR,
          @user_agent : String = DEFAULT_USER_AGENT,
        )
        end
      end

      struct ChatGPTBuilder
        getter access_token : String?
        getter account_id : String?
        getter base_url : String
        getter default_instructions : String?
        getter originator : String
        getter user_agent : String?
        property device_code_handler : Proc(OAuth::DeviceCodePrompt, Nil)?
        property auth_file : String?

        def initialize(
          @access_token : String? = nil,
          @account_id : String? = nil,
          @base_url : String = CHATGPT_API_BASE_URL,
          @default_instructions : String? = DEFAULT_INSTRUCTIONS,
          @originator : String = DEFAULT_ORIGINATOR,
          @user_agent : String? = nil,
        )
        end

        def access_token(token : String) : self
          self.class.new(token, @account_id, @base_url, @default_instructions, @originator, @user_agent)
        end

        def account_id(id : String) : self
          self.class.new(@access_token, id, @base_url, @default_instructions, @originator, @user_agent)
        end

        def base_url(url : String) : self
          self.class.new(@access_token, @account_id, url, @default_instructions, @originator, @user_agent)
        end

        def default_instructions(instructions : String) : self
          self.class.new(@access_token, @account_id, @base_url, instructions, @originator, @user_agent)
        end

        def originator(originator : String) : self
          self.class.new(@access_token, @account_id, @base_url, @default_instructions, originator, @user_agent)
        end

        def user_agent(agent : String) : self
          self.class.new(@access_token, @account_id, @base_url, @default_instructions, @originator, agent)
        end

        # Enable OAuth device-code authentication instead of access-token auth.
        def oauth : self
          self.class.new(@access_token, @account_id, @base_url, @default_instructions, @originator, @user_agent)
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
          token = @access_token || raise "CHATGPT_ACCESS_TOKEN not set"
          client = Client.new(
            token,
            @account_id,
            @base_url,
            @default_instructions,
            @originator,
            @user_agent || DEFAULT_USER_AGENT,
          )
          client
        end
      end

      struct Client
        getter access_token : String
        getter account_id : String?
        getter base_url : String
        getter ext : ChatGPTExt

        def initialize(
          @access_token : String,
          @account_id : String? = nil,
          @base_url : String = CHATGPT_API_BASE_URL,
          @default_instructions : String? = DEFAULT_INSTRUCTIONS,
          @originator : String = DEFAULT_ORIGINATOR,
          @user_agent : String = DEFAULT_USER_AGENT,
        )
          @ext = ChatGPTExt.new(
            auth_source: AuthSource::AccessToken,
            access_token: @access_token,
            account_id: @account_id,
            default_instructions: @default_instructions,
            originator: @originator,
            user_agent: @user_agent,
          )
        end

        def self.builder : ChatGPTBuilder
          ChatGPTBuilder.new
        end

        def self.from_env : self
          token = ENV["CHATGPT_ACCESS_TOKEN"]? || raise "CHATGPT_ACCESS_TOKEN not set"
          account_id = ENV["CHATGPT_ACCOUNT_ID"]?
          base_url = ENV["CHATGPT_API_BASE"]? || ENV["OPENAI_CHATGPT_API_BASE"]? || CHATGPT_API_BASE_URL
          new(token, account_id, base_url)
        end

        def self.from_val(token : String) : self
          new(token)
        end

        # Trigger the OAuth device-code flow. Resolves when user authorizes.
        def oauth_authenticate(authenticator : OAuth::Authenticator) : Nil
          context = authenticator.auth_context
          @access_token = context.access_token
          @account_id = context.account_id
        end

        def completion_model(model : String) : ResponsesCompletionModel
          ResponsesCompletionModel.new(self, model)
        end

        def post(path : String, body : String) : HTTP::Client::Response
          headers = HTTP::Headers{
            "Authorization" => "Bearer #{@access_token}",
            "Content-Type"  => "application/json",
            "Accept"        => "text/event-stream",
            "originator"    => @ext.originator,
            "user-agent"    => @ext.user_agent,
            "session_id"    => Random::Secure.hex(10),
          }
          if account_id = @account_id
            headers["ChatGPT-Account-Id"] = account_id
          end
          HTTP::Client.exec("POST", build_uri(path), headers: headers, body: body)
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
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

        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("chatgpt", @model, request.preamble, nil)

          chatgpt_request = create_chatgpt_request(request)
          response = @client.post("/responses", chatgpt_request.to_json_value.to_json)
          text = response.body
          raise Crig::Completion::CompletionError.from_http_response(response.status_code, text, response.headers) unless response.success?

          # The gateway answers every request with an event stream, so a unary
          # call folds one: its terminal `response.completed` object is the
          # reply document, and the deltas are the content.
          result = if text.lstrip.starts_with?("data:")
                     responses_model.completion_from_sse(text, provider: "chatgpt", repair_envelopes: true)
                   else
                     body = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(text)
                     if error = body.error
                       raise Crig::Completion::CompletionError.provider_error("ChatGPT: #{error.message}")
                     end
                     body.to_completion_response(provider: "chatgpt")
                   end
          if response = result.raw_response
            span.record_response_metadata(response) if response.responds_to?(:get_response_id)
            span.record_token_usage(result.usage) if result.usage.responds_to?(:token_usage)
          end
          span.end_span
          result
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          chatgpt_request = create_chatgpt_request(request)
          response = @client.post("/responses", chatgpt_request.to_json_value.to_json)
          text = response.body
          raise Crig::Completion::CompletionError.from_http_response(response.status_code, text, response.headers) unless response.success?

          # The gateway's event stream is the Responses one, so its decoder is
          # the shared one (which also repairs the codex envelope omissions).
          choices = responses_model.parse_streaming_choices(text, repair_envelopes: true)
          Crig::StreamingCompletionResponse(
            Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
          ).stream_raw_choices(choices)
        end

        # The ported Responses model the dialect rules are applied to.
        private def responses_model : Crig::Providers::OpenAI::ResponsesCompletionModel
          Crig::Providers::OpenAI::ResponsesCompletionModel.new(
            Crig::Providers::OpenAI::Client.new("dummy-key", "https://api.openai.com/v1"),
            @model,
          ).with_system_instructions_placement(
            Crig::Providers::OpenAI::SystemInstructionsPlacement::AllInstructions,
          )
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end

        # The codex gateway's contract (upstream `CHATGPT` dialect): the turn and
        # its tools only, every system message lifted out of `input` into the
        # top-level `instructions`, the gateway's own instructions leading the
        # caller's, and the reasoning asked for because the gateway stores
        # nothing.
        private def create_chatgpt_request(request : Crig::Completion::Request::CompletionRequest) : Crig::Providers::OpenAI::CompletionRequest
          chatgpt_request = responses_model.create_completion_request(request)

          instructions = chatgpt_request.instructions
          if default = @client.ext.default_instructions
            instructions = merge_instructions(default, instructions)
          end

          # The sampling and storage parameters are not the gateway's to accept,
          # it answers every request with an event stream, and the reasoning is
          # asked for because it stores nothing to replay from.
          chatgpt_request
            .with_instructions(instructions)
            .with_temperature(nil)
            .with_max_output_tokens(nil)
            .with_stream(true)
            .with_additional_parameters(
              chatgpt_request.additional_parameters
                .with_store(false)
                .ensure_encrypted_reasoning_include,
            )
        end

        private def merge_instructions(default : String, existing : String?) : String
          case existing.try(&.strip)
          when nil, ""
            default
          when .includes?(default)
            existing.not_nil! # ameba:disable Lint/NotNil
          else
            "#{default}\n\n#{existing}"
          end
        end
      end
    end
  end
end
