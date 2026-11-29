require "http/client"
require "../wire/secret"

module Crig
  module Providers
    module XiaomiMimo
      # Xiaomi MiMo API provider — OpenAI-compatible and Anthropic-compatible chat APIs.
      XIAOMI_MIMO_API_BASE_URL = "https://api.xiaomimimo.com/v1"
      ANTHROPIC_API_BASE_URL   = "https://api.xiaomimimo.com/anthropic/v1"

      # The provider name both of its wires report (upstream
      # `providers/xiaomimimo.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "xiaomimimo"

      MIMO_V2_FLASH = "mimo-v2-flash"
      MIMO_V2_OMNI  = "mimo-v2-omni"
      MIMO_V2_PRO   = "mimo-v2-pro"
      MIMO_V2_5     = "mimo-v2.5"
      MIMO_V2_5_PRO = "mimo-v2.5-pro"

      struct XiaomiMimoBuilder
      end

      struct ClientBuilder
        getter api_key : Crig::Wire::Secret?
        getter base_url : String

        def initialize(@api_key : Crig::Wire::Secret? = nil, @base_url : String = XIAOMI_MIMO_API_BASE_URL)
        end

        def api_key(api_key : String | Crig::Wire::Secret) : self
          key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
          self.class.new(key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          key = @api_key || raise "XIAOMI_MIMO_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      # Xiaomi MiMo's client. The credential is a `Wire::Secret`, so no rendering
      # of the client states it; `api_key` is the one accessor that reaches the
      # value, and only the header that sends it does.
      struct Client
        getter secret : Crig::Wire::Secret
        getter base_url : String

        def initialize(secret : String | Crig::Wire::Secret, @base_url : String = XIAOMI_MIMO_API_BASE_URL)
          @secret = secret.is_a?(Crig::Wire::Secret) ? secret : Crig::Wire::Secret.from(secret)
        end

        # The credential itself, for the header that sends it.
        def api_key : String
          @secret.expose
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        # Upstream's dialect names a base-URL override
        # (`base_url_env: Some("XIAOMI_MIMO_API_BASE")`), so an operator can
        # point the client at a proxy or a regional endpoint.
        def self.from_env : self
          api_key = Crig::Client.env_required("XIAOMI_MIMO_API_KEY")
          base_url = Crig::Client.env_optional("XIAOMI_MIMO_API_BASE") || XIAOMI_MIMO_API_BASE_URL
          new(api_key, base_url)
        end

        def self.from_val(input : String) : self
          new(input, XIAOMI_MIMO_API_BASE_URL)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        # The configuration every wire this client builds comes from
        # (upstream `OpenAIConfig`): the Xiaomi MiMo dialect, the credential and
        # the base URL the client holds. It is data a host may store, and the
        # credential is never written out.
        def config : Crig::Providers::OpenAI::OpenAIConfig
          Crig::Providers::OpenAI::OpenAIConfig.with_key(
            Crig::Providers::OpenAI::Wire::Dialects::XIAOMIMIMO,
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

        # Both modes go through the v0.43 wire with Xiaomi MiMo's dialect quirks
        # (upstream #2538): the provider is upstream's `openai_vendor!` on the
        # `XIAOMIMIMO` dialect, whose `Dialect::gateway` adds nothing to the
        # baseline, so `Quirks.compatible` is the whole configuration. One
        # decoder folds both reply shapes, so a specific tool choice reaches the
        # endpoint the way the shared wire spells it (the legacy builder refused
        # it locally) and a stream carries the folded terminal record.
        #
        # The credential is the dialect's `Auth::Bearer`, as upstream sends it;
        # the legacy client spelled the same key as an `api-key` header.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("xiaomimimo", @model, request.preamble, nil)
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
        include Crig::CompletionClient(Crig::Providers::XiaomiMimo::CompletionModel)
      end

      struct XiaomiMimoAnthropicBuilder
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
            base_url: Crig::Providers::Anthropic.normalize_anthropic_base_url(base_url),
            anthropic_version: anthropic_version,
            anthropic_betas: anthropic_betas,
          )
        end

        def self.builder : AnthropicClientBuilder
          raise "Use AnthropicClient.builder(api_key) instead"
        end

        def self.from_env : self
          api_key = Crig::Client.env_required("XIAOMI_MIMO_API_KEY")
          builder = AnthropicClientBuilder.new(api_key)

          if primary = Crig::Client.env_optional("XIAOMI_MIMO_ANTHROPIC_API_BASE")
            builder = builder.base_url(primary)
          elsif fallback = Crig::Client.env_optional("XIAOMI_MIMO_API_BASE")
            builder = builder.base_url(XiaomiMimo.normalize_anthropic_base_url(fallback))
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
          normalized
        elsif normalized == XIAOMI_MIMO_API_BASE_URL.rstrip('/')
          ANTHROPIC_API_BASE_URL
        elsif normalized.ends_with?("/v1")
          normalized[0...-"/v1".size] + "/anthropic/v1"
        else
          normalized + "/anthropic/v1"
        end
      end

      def self.resolve_anthropic_base_override(primary : String?, fallback : String?) : String?
        if primary
          primary
        elsif fallback
          normalize_anthropic_base_url(fallback)
        end
      end
    end
  end
end

require "./xiaomimimo/reads_images"
