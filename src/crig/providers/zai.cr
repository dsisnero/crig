require "http/client"

require "../wire/secret"

module Crig
  module Providers
    module ZAI
      # Z.AI API provider — OpenAI-compatible chat API with general and coding entrypoints.
      GENERAL_API_BASE_URL   = "https://api.z.ai/api/paas/v4"
      CODING_API_BASE_URL    = "https://api.z.ai/api/coding/paas/v4"
      ANTHROPIC_API_BASE_URL = "https://api.z.ai/api/anthropic"

      # The provider key both of its wires report (upstream
      # `providers/zai.rs::PROVIDER_NAME`): the dialect name and the typed
      # provider-options key.
      PROVIDER_NAME = "zai"

      GLM_4_6      = "glm-4.6"
      GLM_4_6_AIR  = "glm-4.6-air"
      GLM_4_6_X    = "glm-4.6-x"
      GLM_4_5      = "glm-4.5"
      GLM_4_5_AIR  = "glm-4.5-air"
      GLM_4_5V     = "glm-4.5v"
      GLM_4_5_AIRX = "glm-4.5-airx"

      struct ZAiExt
      end

      struct ZAiBuilder
      end

      struct ClientBuilder
        getter api_key : Crig::Wire::Secret?
        getter base_url : String

        def initialize(@api_key : Crig::Wire::Secret? = nil, @base_url : String = GENERAL_API_BASE_URL)
        end

        def api_key(api_key : String | Crig::Wire::Secret) : self
          key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          self.class.new(key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def general : self
          base_url(GENERAL_API_BASE_URL)
        end

        def coding : self
          base_url(CODING_API_BASE_URL)
        end

        def build : Client
          key = @api_key || raise "ZAI_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      # Z.AI's client. The credential is a `Wire::Secret`, so no rendering of the
      # client states it; `api_key` is the one accessor that reaches the value,
      # and only the header that sends it does.
      struct Client
        getter secret : Crig::Wire::Secret
        getter base_url : String

        def initialize(secret : String | Crig::Wire::Secret, @base_url : String = GENERAL_API_BASE_URL)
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
          api_key = Crig::Client.env_required("ZAI_API_KEY")
          base_url = Crig::Client.env_optional("ZAI_API_BASE") || GENERAL_API_BASE_URL
          new(api_key, base_url)
        end

        def self.from_val(input : String) : self
          new(input, GENERAL_API_BASE_URL)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the Z.AI dialect, the credential and the
        # base URL the client holds, general or coding. It is data a host may
        # store, and the credential is never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::ZAI,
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

        # Both modes go through the v0.43 wire with Z.AI's dialect quirks
        # (upstream #2538): the provider is upstream's `openai_vendor!` on the
        # `ZAI` dialect, whose `Dialect::gateway` adds nothing to the baseline,
        # so `Quirks.compatible` is the whole configuration for both of Z.AI's
        # OpenAI-compatible endpoints (`ZAI` general, `ZAI_CODING`), which differ
        # only by the base URL the client holds. One decoder folds both reply
        # shapes, so a specific tool choice reaches the endpoint the way the
        # shared wire spells it (the legacy builder refused it locally).
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("zai", @model, request.preamble, nil)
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
        include Crig::CompletionClient(Crig::Providers::ZAI::CompletionModel)
      end

      struct ZAiAnthropicExt
      end

      struct ZAiAnthropicBuilder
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
          @base_url : String = ANTHROPIC_API_BASE_URL,
          @anthropic_version : String = Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST,
          @anthropic_betas : Array(String) = [] of String,
        )
          @secret = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
        end

        # The credential itself, for the Anthropic client this builder builds.
        def api_key : String
          @secret.expose
        end

        def api_key(api_key : String | Crig::Wire::Secret) : self
          self.class.new(api_key, @base_url, @anthropic_version, @anthropic_betas)
        end

        def base_url(base_url : String) : self
          self.class.new(@secret, base_url, @anthropic_version, @anthropic_betas)
        end

        def general : self
          base_url(ANTHROPIC_API_BASE_URL)
        end

        def coding : self
          base_url(ANTHROPIC_API_BASE_URL)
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
          api_key = Crig::Client.env_required("ZAI_API_KEY")
          builder = AnthropicClientBuilder.new(api_key)

          if primary = Crig::Client.env_optional("ZAI_ANTHROPIC_API_BASE")
            builder = builder.base_url(primary)
          elsif fallback = Crig::Client.env_optional("ZAI_API_BASE")
            builder = builder.base_url(ZAI.normalize_anthropic_base_url(fallback))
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

        if normalized.includes?("/anthropic")
          base_url
        elsif normalized == GENERAL_API_BASE_URL.rstrip('/')
          ANTHROPIC_API_BASE_URL
        elsif normalized == CODING_API_BASE_URL.rstrip('/')
          ANTHROPIC_API_BASE_URL
        elsif normalized.ends_with?("/api/paas/v4")
          normalized[0...-"/api/paas/v4".size] + "/api/anthropic"
        elsif normalized.ends_with?("/api/coding/paas/v4")
          normalized[0...-"/api/coding/paas/v4".size] + "/api/anthropic"
        else
          base_url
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

require "./zai/reads_images"
