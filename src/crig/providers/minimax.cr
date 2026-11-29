require "http/client"
require "../wire/secret"

module Crig
  module Providers
    module MiniMax
      # MiniMax API provider — OpenAI-compatible chat API with global and China entrypoints.
      GLOBAL_API_BASE_URL           = "https://api.minimax.io/v1"
      CHINA_API_BASE_URL            = "https://api.minimaxi.com/v1"
      GLOBAL_ANTHROPIC_API_BASE_URL = "https://api.minimax.io/anthropic"
      CHINA_ANTHROPIC_API_BASE_URL  = "https://api.minimaxi.com/anthropic"

      # The provider name both of its wires report (upstream
      # `providers/minimax.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "minimax"

      MINIMAX_M2_7           = "MiniMax-M2.7"
      MINIMAX_M2_7_HIGHSPEED = "MiniMax-M2.7-highspeed"
      MINIMAX_M2_5           = "MiniMax-M2.5"
      MINIMAX_M2_5_HIGHSPEED = "MiniMax-M2.5-highspeed"
      MINIMAX_M2_1           = "MiniMax-M2.1"
      MINIMAX_M2_1_HIGHSPEED = "MiniMax-M2.1-highspeed"
      MINIMAX_M2             = "MiniMax-M2"

      struct MiniMaxExt
      end

      struct MiniMaxBuilder
      end

      struct ClientBuilder
        getter api_key : Crig::Wire::Secret?
        getter base_url : String

        def initialize(@api_key : Crig::Wire::Secret? = nil, @base_url : String = GLOBAL_API_BASE_URL)
        end

        def api_key(api_key : String | Crig::Wire::Secret) : self
          key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          self.class.new(key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def global : self
          base_url(GLOBAL_API_BASE_URL)
        end

        def china : self
          base_url(CHINA_API_BASE_URL)
        end

        def build : Client
          key = @api_key || raise "MINIMAX_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      # MiniMax's client. The credential is a `Wire::Secret`, so no rendering of
      # the client states it; `api_key` is the one accessor that reaches the
      # value, and only the bearer header (or the Anthropic delegation) does.
      struct Client
        getter secret : Crig::Wire::Secret
        getter base_url : String

        def initialize(secret : String | Crig::Wire::Secret, @base_url : String = GLOBAL_API_BASE_URL)
          @secret = secret.is_a?(Crig::Wire::Secret) ? secret : Crig::Wire::Secret.from(secret)
        end

        # The credential itself, for the header that sends it.
        def api_key : String
          @secret.expose
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("MINIMAX_API_KEY")
          base_url = Crig::Client.env_optional("MINIMAX_API_BASE") || GLOBAL_API_BASE_URL
          new(api_key, base_url)
        end

        def self.from_val(input : String) : self
          new(input, GLOBAL_API_BASE_URL)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the MiniMax dialect, the credential and the
        # base URL the client holds, whichever of the two entrypoints it is. It
        # is data a host may store, and the credential is never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::MINIMAX,
            @secret,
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

        # Both modes go through the v0.43 wire with MiniMax's dialect quirks
        # (upstream #2538): the provider is upstream's `openai_vendor!` on the
        # `MINIMAX` dialect, whose `Dialect::gateway` adds nothing to the
        # baseline, so `Quirks.compatible` is the whole configuration. One
        # decoder folds both reply shapes, so a specific tool choice reaches the
        # endpoint the way the shared wire spells it (the legacy builder refused
        # it locally), a tool call whose `arguments` arrive as a JSON object
        # decodes, and a stream carries the folded terminal record.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("minimax", @model, request.preamble, nil)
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
        include Crig::CompletionClient(Crig::Providers::MiniMax::CompletionModel)
      end

      # Anthropic-compatible API path
      struct MiniMaxAnthropicExt
      end

      struct MiniMaxAnthropicBuilder
        property anthropic_version : String = Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST
        property anthropic_betas : Array(String) = [] of String
      end

      struct AnthropicClientBuilder
        getter secret : Crig::Wire::Secret
        getter base_url : String
        getter anthropic_version : String
        getter anthropic_betas : Array(String)

        def initialize(
          api_key : String | Crig::Wire::Secret,
          @base_url : String = GLOBAL_ANTHROPIC_API_BASE_URL,
          @anthropic_version : String = Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST,
          @anthropic_betas : Array(String) = [] of String,
        )
          @secret = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
        end

        # The credential itself, for the Anthropic client this builder builds.
        def api_key : String
          @secret.expose
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url, @anthropic_version, @anthropic_betas)
        end

        def base_url(base_url : String) : self
          self.class.new(@secret, base_url, @anthropic_version, @anthropic_betas)
        end

        def global : self
          base_url(GLOBAL_ANTHROPIC_API_BASE_URL)
        end

        def china : self
          base_url(CHINA_ANTHROPIC_API_BASE_URL)
        end

        def anthropic_version(version : String) : self
          self.class.new(@secret, @base_url, version, @anthropic_betas)
        end

        def anthropic_beta(beta : String) : self
          self.class.new(@secret, @base_url, @anthropic_version, @anthropic_betas + [beta])
        end

        def anthropic_betas(betas : Array(String)) : self
          self.class.new(@secret, @base_url, @anthropic_version, @anthropic_betas + betas)
        end

        def build : AnthropicClient
          AnthropicClient.new(@secret, @base_url, @anthropic_version, @anthropic_betas)
        end
      end

      struct AnthropicClient
        include Crig::CompletionClient(Crig::Providers::Anthropic::CompletionModel)

        getter inner : Crig::Providers::Anthropic::Client

        def initialize(api_key : String | Crig::Wire::Secret, base_url : String, anthropic_version : String, anthropic_betas : Array(String))
          secret = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          @inner = Crig::Providers::Anthropic::Client.new(
            api_key: Crig::Providers::Anthropic::AnthropicKey.new(secret),
            base_url: Anthropic.normalize_anthropic_base_url(base_url),
            anthropic_version: anthropic_version,
            anthropic_betas: anthropic_betas,
          )
        end

        def self.builder : AnthropicClientBuilder
          raise "Use AnthropicClient.builder(api_key) instead"
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("MINIMAX_API_KEY")
          builder = AnthropicClientBuilder.new(api_key)

          if primary = Crig::Client.env_optional("MINIMAX_ANTHROPIC_API_BASE")
            builder = builder.base_url(primary)
          elsif fallback = Crig::Client.env_optional("MINIMAX_API_BASE")
            builder = builder.base_url(MiniMax.normalize_anthropic_base_url(fallback))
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

      def self.normalize_anthropic_base_url(base_url : String) : String
        normalized = base_url.rstrip('/')

        if normalized == GLOBAL_API_BASE_URL.rstrip('/')
          GLOBAL_ANTHROPIC_API_BASE_URL
        elsif normalized == CHINA_API_BASE_URL.rstrip('/')
          CHINA_ANTHROPIC_API_BASE_URL
        elsif normalized.ends_with?("/anthropic")
          normalized
        elsif normalized.ends_with?("/v1")
          normalized[0...-"/v1".size] + "/anthropic"
        else
          normalized + "/anthropic"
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

require "./minimax/reads_images"
