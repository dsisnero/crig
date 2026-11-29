require "http/client"

module Crig
  module Providers
    module Moonshot
      MOONSHOT_API_BASE_URL             = "https://api.moonshot.cn/v1"
      MOONSHOT_GLOBAL_API_BASE_URL      = "https://api.moonshot.ai/v1"
      MOONSHOT_ANTHROPIC_BASE_URL       = "https://api.moonshot.ai/anthropic"
      MOONSHOT_CHINA_ANTHROPIC_BASE_URL = "https://api.moonshot.cn/anthropic"

      # Model ids follow https://platform.kimi.ai/docs/models, which also lists
      # the discontinued `moonshot-v1-*`, `kimi-k2*` and `kimi-k2.5` ids
      # (upstream #2459, #2465).
      KIMI_K3                  = "kimi-k3"
      KIMI_K2_7_CODE           = "kimi-k2.7-code"
      KIMI_K2_7_CODE_HIGHSPEED = "kimi-k2.7-code-highspeed"
      KIMI_K2_6                = "kimi-k2.6"

      # The provider name both of its wires report (upstream
      # `providers/moonshot.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "moonshot"

      struct MoonshotBuilder
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = MOONSHOT_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def global : self
          base_url(MOONSHOT_GLOBAL_API_BASE_URL)
        end

        def china : self
          base_url(MOONSHOT_API_BASE_URL)
        end

        def build : Client
          key = @api_key || raise "MOONSHOT_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = MOONSHOT_API_BASE_URL)
        end

        def self.new(api_key : String, base_url : String = MOONSHOT_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("MOONSHOT_API_KEY")
          new(api_key, MOONSHOT_API_BASE_URL)
        end

        def self.from_val(input : String) : self
          new(input, MOONSHOT_API_BASE_URL)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the Moonshot dialect, the credential and
        # the base URL the client holds, global or China. It is data a host may
        # store, and the credential is never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::MOONSHOT,
            @api_key.token,
          ).with_base_url(@base_url)
        end
      end

      struct CompletionModel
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

        # Both modes go through the v0.43 wire with Moonshot's dialect quirks
        # (upstream #2538): the provider is upstream's `openai_vendor!` on the
        # `MOONSHOT` dialect, which rejects `json_schema` response formats and
        # takes only `auto`/`none` for a tool choice, so the rewrite steers a
        # `required` choice with an extra user turn and refuses a specific one
        # before anything is sent. One decoder folds both reply shapes, so a
        # stream carries the folded turn and a unary reply keeps the terminal
        # record the legacy conversion dropped.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("moonshot", @model, request.preamble, nil)
          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = @client.config.chat(@model)
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Moonshot::CompletionModel)
      end

      struct MoonshotAnthropicExt
      end

      struct MoonshotAnthropicBuilder
        property anthropic_version : String = Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST
        property anthropic_betas : Array(String) = [] of String
      end

      struct AnthropicClientBuilder
        getter api_key : String
        getter base_url : String
        getter anthropic_version : String
        getter anthropic_betas : Array(String)

        def initialize(
          @api_key : String,
          @base_url : String = MOONSHOT_ANTHROPIC_BASE_URL,
          @anthropic_version : String = Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST,
          @anthropic_betas : Array(String) = [] of String,
        )
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url, @anthropic_version, @anthropic_betas)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url, @anthropic_version, @anthropic_betas)
        end

        def global : self
          base_url(MOONSHOT_ANTHROPIC_BASE_URL)
        end

        def china : self
          base_url(MOONSHOT_CHINA_ANTHROPIC_BASE_URL)
        end

        def anthropic_version(version : String) : self
          self.class.new(@api_key, @base_url, version, @anthropic_betas)
        end

        def anthropic_beta(beta : String) : self
          self.class.new(@api_key, @base_url, @anthropic_version, @anthropic_betas + [beta])
        end

        def anthropic_betas(betas : Array(String)) : self
          self.class.new(@api_key, @base_url, @anthropic_version, @anthropic_betas + betas)
        end

        def build : AnthropicClient
          AnthropicClient.new(@api_key, @base_url, @anthropic_version, @anthropic_betas)
        end
      end

      struct AnthropicClient
        include Crig::CompletionClient(Crig::Providers::Anthropic::CompletionModel)

        getter inner : Crig::Providers::Anthropic::Client

        def initialize(api_key : String, base_url : String, anthropic_version : String, anthropic_betas : Array(String))
          @inner = Crig::Providers::Anthropic::Client.new(
            api_key: api_key,
            base_url: Anthropic.normalize_anthropic_base_url(base_url),
            anthropic_version: anthropic_version,
            anthropic_betas: anthropic_betas,
          )
        end

        def self.builder : AnthropicClientBuilder
          raise "Use AnthropicClient.builder(api_key) instead"
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("MOONSHOT_API_KEY")
          builder = AnthropicClientBuilder.new(api_key)

          if primary = Crig::Client.env_optional("MOONSHOT_ANTHROPIC_API_BASE")
            builder = builder.base_url(primary)
          elsif fallback = Crig::Client.env_optional("MOONSHOT_API_BASE")
            if normalized = Moonshot.normalize_anthropic_base_url(fallback)
              builder = builder.base_url(normalized)
            end
          end

          builder.build
        end

        def self.from_val(input : String) : self
          AnthropicClientBuilder.new(input).build
        end

        def completion_model(model : String) : Crig::Providers::Anthropic::CompletionModel
          @inner.completion_model(model)
        end

        delegate agent, to: @inner
        delegate extractor, to: @inner
      end

      def self.normalize_anthropic_base_url(base_url : String) : String?
        if base_url.includes?("/anthropic")
          return base_url
        end
        normalized = base_url.rstrip('/')
        if normalized.ends_with?("/v1")
          normalized[0...-"/v1".size] + "/anthropic"
        end
      end

      def self.resolve_anthropic_base_override(primary : String?, fallback : String?) : String?
        if primary
          primary
        elsif fallback
          normalize_anthropic_base_url(fallback)
        end
      end

      def self.anthropic_beta : AnthropicClientBuilder | Crig::Nothing
        raise "Use AnthropicClientBuilder#anthropic_beta on an Anthropic client builder"
      end

      def self.anthropic_betas : AnthropicClientBuilder | Crig::Nothing
        raise "Use AnthropicClientBuilder#anthropic_betas on an Anthropic client builder"
      end

      def self.anthropic_version : AnthropicClientBuilder | Crig::Nothing
        raise "Use AnthropicClientBuilder#anthropic_version on an Anthropic client builder"
      end
    end
  end
end

require "./moonshot/reads_images"
