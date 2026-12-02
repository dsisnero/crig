require "./dialect"

module Crig
  module Providers
    module OpenAI
      module Wire
        # The registered OpenAI-compatible dialects (upstream
        # `providers/openai/wire/dialects.rs`, #2538). A dialect is looked up
        # by name when a stored configuration is reloaded, so every dialect a
        # build supports must appear in `all`.
        module Dialects
          # Azure reads its API version from the environment because every
          # Azure route carries it and no default addresses the right API.
          AZURE_API_VERSION_ENV = "AZURE_API_VERSION"

          # Default Azure API version when no environment override is read.
          AZURE_DEFAULT_API_VERSION = "2024-10-21"

          # Azure versions its speech endpoint separately from the rest.
          AZURE_AUDIO_API_VERSION_ENV = "AZURE_AUDIO_API_VERSION"

          # Default Azure speech API version.
          AZURE_DEFAULT_AUDIO_API_VERSION = "2025-04-01-preview"

          # Official OpenAI: the Responses endpoint by default, Chat
          # Completions beside it.
          OPENAI = Dialect.new(
            name: "openai",
            base_url: "https://api.openai.com/v1",
            api_key_env: "OPENAI_API_KEY",
            base_url_env: "OPENAI_BASE_URL",
            request_id_header: "x-request-id",
            quirks: Quirks.new(
              chat: Chat::Quirks.openai,
              completion_route: Route::Responses,
            ),
          )

          # Azure OpenAI: the deployment is in the URL, the API version is a
          # query parameter, and the credential is an `api-key` header.
          AZURE = Dialect.new(
            name: "azure.openai",
            # The base URL is the account's own resource endpoint; there is no
            # shared host, so the dialect names none.
            base_url: "",
            api_key_env: "AZURE_API_KEY",
            base_url_env: "AZURE_ENDPOINT",
            # Azure tokens require bearer authentication rather than the
            # api-key header.
            alternate_auth: AuthAlternative.new("AZURE_TOKEN", Auth::Bearer),
            quirks: Quirks.new(
              chat: Chat::Quirks.azure,
              auth: Auth::ApiKeyHeader,
              # Verifying a credential without deploying and spending tokens
              # is not offered.
              verify_path: "",
              transcription_path: "/audio/translations",
              # The deployment is in the URL, so the body carries no model.
              embedding: EmbeddingQuirks.new(sends_model_field: false),
            ),
          )

          # DeepSeek.
          DEEPSEEK = Dialect.new(
            name: "deepseek",
            base_url: "https://api.deepseek.com",
            api_key_env: "DEEPSEEK_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.deepseek,
              verify_path: "/user/balance",
            ),
          )

          # Groq.
          GROQ = Dialect.new(
            name: "groq",
            base_url: "https://api.groq.com/openai/v1",
            api_key_env: "GROQ_API_KEY",
            request_id_header: "x-request-id",
            quirks: Quirks.new(chat: Chat::Quirks.groq),
          )

          # Hyperbolic.
          HYPERBOLIC = Dialect.new(
            name: "hyperbolic",
            # The bare host: the chat path carries its own `/v1`.
            base_url: "https://api.hyperbolic.xyz",
            api_key_env: "HYPERBOLIC_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.hyperbolic,
              embeddings_path: "/v1/embeddings",
              models_path: "/v1/models",
              verify_path: "/models",
              image_generation_path: "/v1/image/generation",
              audio_generation_path: "/v1/audio/generation",
              image_body: ImageBody::Hyperbolic,
              # Speech is addressed by *language* here, and answered with the
              # audio base64-encoded in a JSON envelope.
              speech_body: SpeechBody::Hyperbolic,
            ),
          )

          # Mira's gateway.
          MIRA = Dialect.new(
            name: "mira",
            base_url: "https://api.mira.network",
            api_key_env: "MIRA_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.mira,
              models_path: "/v1/models",
              verify_path: "/user-credits",
            ),
          )

          # Perplexity.
          PERPLEXITY = Dialect.new(
            name: "perplexity",
            base_url: "https://api.perplexity.ai",
            api_key_env: "PERPLEXITY_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.perplexity,
              # No endpoint checks a credential without spending tokens.
              verify_path: "",
            ),
          )

          # The width contract of Mistral's embedding models (upstream
          # `MISTRAL_EMBEDDING_WIDTHS`).
          #
          # `mistral-embed` is fixed at 1024 and reads no width field: Mistral
          # answers any other value with an error rather than truncating, so a
          # request naming one is refused before it is built. Codestral Embed
          # is configurable up to 3072 and takes its width as
          # `output_dimension`. The dated aliases are listed beside their
          # rolling names because a caller pinning `mistral-embed-2312` gets
          # the same model.
          MISTRAL_EMBEDDING_WIDTHS = [
            ModelWidth.new(
              ::Crig::Providers::Mistral::MISTRAL_EMBED,
              1024,
              AcceptedWidths.fixed,
            ),
            ModelWidth.new("mistral-embed-2312", 1024, AcceptedWidths.fixed),
            ModelWidth.new(
              ::Crig::Providers::Mistral::CODESTRAL_EMBED,
              nil,
              AcceptedWidths.range(0, 3072, "to be at most 3072 for Codestral Embed"),
            ),
            ModelWidth.new(
              "codestral-embed-2505",
              nil,
              AcceptedWidths.range(0, 3072, "to be at most 3072 for Codestral Embed"),
            ),
          ] of ModelWidth

          # Doubleword's only embedding model, which OpenAI's shared
          # `text-embedding-*` table does not know (upstream
          # `DOUBLEWORD_EMBEDDING_WIDTHS`).
          DOUBLEWORD_EMBEDDING_WIDTHS = [
            ModelWidth.new(
              ::Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B,
              4096,
              AcceptedWidths.range(32, 4096, "to be between 32 and 4096"),
            ),
          ] of ModelWidth

          # Together AI.
          TOGETHER = Dialect.new(
            name: "together",
            # The bare host: every path carries its own `/v1`.
            base_url: "https://api.together.xyz",
            api_key_env: "TOGETHER_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.together,
              embeddings_path: "/v1/embeddings",
              models_path: "/v1/models",
              verify_path: "/models",
              embedding: EmbeddingQuirks.new(
                requires_usage: false,
                supports_encoding_format: false,
                supports_user: false,
              ),
            ),
          )

          # Hugging Face's inference router.
          HUGGINGFACE = Dialect.new(
            name: "huggingface",
            base_url: "https://router.huggingface.co",
            api_key_env: "HUGGINGFACE_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.huggingface,
              verify_path: "/api/whoami-v2",
              # Transcription and image generation address `/{model}` at the
              # router root, not a fixed path under `/v1`.
              model_is_modality_path: true,
              # The router's image endpoint takes none of OpenAI's fields and
              # answers with the image bytes rather than a JSON envelope.
              image_body: ImageBody::HuggingFace,
            ),
          )

          # A local `llama-server`.
          LLAMACPP = Dialect.new(
            name: "llamacpp",
            base_url: "http://localhost:8080/v1",
            api_key_env: "LLAMACPP_API_KEY",
            base_url_env: "LLAMACPP_API_BASE_URL",
            quirks: Quirks.new(
              chat: Chat::Quirks.llamacpp,
              # A server started without `--api-key` rejects a request that
              # carries an `Authorization` header.
              auth: Auth::OptionalBearer,
              verify_path: "/props",
              # These management routes live at the server root, outside /v1.
              root_relative_routes: [
                "/props",
                "/health",
                "/slots",
                "/metrics",
                "/tokenize",
                "/detokenize",
                "/apply-template",
                "/infill",
                "/lora-adapters",
              ],
              rerank_path: "/rerank",
              # This is a batching hint; the server documents no document cap.
              rerank_max_documents: 1024,
              # `llama-server`'s embeddings handler reads no width field, so
              # sending one would leave `ndims` describing vectors the server
              # never returned.
              embedding: EmbeddingQuirks.new(dimensions: DimensionsField::Ignored),
            ),
          )

          # Mistral.
          MISTRAL = Dialect.new(
            name: "mistral",
            # The bare host: every path carries its own `/v1`.
            base_url: "https://api.mistral.ai",
            api_key_env: "MISTRAL_API_KEY",
            request_id_header: "mistral-correlation-id",
            quirks: Quirks.new(
              chat: Chat::Quirks.mistral,
              embeddings_path: "/v1/embeddings",
              models_path: "/v1/models",
              verify_path: "/v1/models",
              transcription_path: "/v1/audio/transcriptions",
              embedding: EmbeddingQuirks.new(
                max_documents: 256,
                supports_user: false,
                # Codestral Embed takes its width as `output_dimension`.
                dimensions: DimensionsField::OutputDimension,
                widths: MISTRAL_EMBEDDING_WIDTHS,
              ),
            ),
          )

          # OpenRouter.
          OPENROUTER = Dialect.new(
            name: "openrouter",
            base_url: "https://openrouter.ai/api/v1",
            api_key_env: "OPENROUTER_API_KEY",
            quirks: Quirks.new(
              chat: Chat::Quirks.openrouter,
              verify_path: "/key",
              # Its speech-to-text route takes the audio base64 in a JSON
              # body, not a multipart upload.
              transcription_body: TranscriptionBody::InputAudioJson,
              embedding: EmbeddingQuirks.new(requires_usage: false),
              # The Responses route accepts system instructions as input
              # messages.
              responses: ResponsesQuirks.new(
                system_instructions: SystemInstructionsPlacement::InputSystemMessages,
              ),
            ),
          )

          # Venice.
          VENICE = Dialect.new(
            name: "venice",
            base_url: "https://api.venice.ai/api/v1",
            api_key_env: "VENICE_API_KEY",
            base_url_env: "VENICE_BASE_URL",
            quirks: Quirks.new(
              chat: Chat::Quirks.compatible,
              image_generation_path: "/image/generate",
              # Its own endpoint, so its own body and its own reply:
              # `width`/`height` rather than OpenAI's `size`, and `images`
              # holding the base64 payloads themselves.
              image_body: ImageBody::Venice,
            ),
          )

          # Doubleword.
          DOUBLEWORD = Dialect.new(
            name: "doubleword",
            base_url: "https://api.doubleword.ai/v1",
            api_key_env: "DOUBLEWORD_API_KEY",
            base_url_env: "DOUBLEWORD_BASE_URL",
            quirks: Quirks.new(
              chat: Chat::Quirks.doubleword,
              embedding: EmbeddingQuirks.new(
                requires_usage: false,
                supports_encoding_format: false,
                supports_user: false,
                widths: DOUBLEWORD_EMBEDDING_WIDTHS,
                # Doubleword refuses a zero width itself, and stating it here
                # keeps the refusal ahead of a request that cannot succeed.
                refuse_zero_width: "to be greater than zero",
              ),
            ),
          )

          # Z.AI's OpenAI-compatible half. Its Anthropic half is a separate
          # wire.
          ZAI = Dialect.new(
            name: "zai",
            base_url: "https://api.z.ai/api/paas/v4",
            api_key_env: "ZAI_API_KEY",
            base_url_env: "ZAI_API_BASE",
            quirks: Quirks.new(chat: Chat::Quirks.new(finishes: {
              "model_context_window_exceeded" => Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length),
              "sensitive"                     => Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter),
            })),
          )

          # Z.AI's coding endpoint: the same dialect at a different base URL.
          ZAI_CODING = ZAI.with_base_url("https://api.z.ai/api/coding/paas/v4")

          # MiniMax's OpenAI-compatible half (global).
          MINIMAX = Dialect.new(
            name: "minimax",
            base_url: "https://api.minimax.io/v1",
            api_key_env: "MINIMAX_API_KEY",
            base_url_env: "MINIMAX_API_BASE",
            quirks: Quirks.new(chat: Chat::Quirks.compatible),
          )

          # MiniMax's China endpoint.
          MINIMAX_CHINA = MINIMAX.with_base_url("https://api.minimaxi.com/v1")

          # Moonshot's OpenAI-compatible half (global).
          MOONSHOT = Dialect.new(
            name: "moonshot",
            base_url: "https://api.moonshot.ai/v1",
            api_key_env: "MOONSHOT_API_KEY",
            base_url_env: "MOONSHOT_API_BASE",
            quirks: Quirks.new(chat: Chat::Quirks.moonshot),
          )

          # Moonshot's China endpoint.
          MOONSHOT_CHINA = MOONSHOT.with_base_url("https://api.moonshot.cn/v1")

          # Xiaomi MiMo's OpenAI-compatible half.
          XIAOMIMIMO = Dialect.new(
            name: "xiaomimimo",
            base_url: "https://api.xiaomimimo.com/v1",
            api_key_env: "XIAOMI_MIMO_API_KEY",
            base_url_env: "XIAOMI_MIMO_API_BASE",
            quirks: Quirks.new(chat: Chat::Quirks.xiaomimimo),
          )

          # xAI: the Responses endpoint by default, with its own
          # system-message placement and contract.
          XAI = Dialect.new(
            name: "xai",
            base_url: "https://api.x.ai",
            api_key_env: "XAI_API_KEY",
            request_id_header: "x-request-id",
            quirks: Quirks.new(
              chat: Chat::Quirks.compatible,
              completion_route: Route::Responses,
              embeddings_path: "/v1/embeddings",
              models_path: "/v1/models",
              verify_path: "/v1/api-key",
              transcription_path: "/v1/audio/transcriptions",
              image_generation_path: "/v1/images/generations",
              audio_generation_path: "/v1/tts",
              image_body: ImageBody::Xai,
              speech_body: SpeechBody::Xai,
              responses: ResponsesQuirks.new(
                path: "/v1/responses",
                system_instructions: SystemInstructionsPlacement::InputSystemMessages,
                contract: ResponsesContract::Xai,
              ),
            ),
          )

          # ChatGPT's codex gateway: always streamed, its own instruction
          # placement, and a caller identity every request carries.
          CHATGPT = Dialect.new(
            name: "chatgpt",
            base_url: Crig::Providers::ChatGPT::CHATGPT_API_BASE_URL,
            api_key_env: "CHATGPT_ACCESS_TOKEN",
            base_url_env: "CHATGPT_API_BASE",
            request_id_header: "x-request-id",
            quirks: Quirks.new(
              chat: Chat::Quirks.new(output_cap: Chat::OutputCap::OpenAiReasoningFamilies, accepts_file_ids: false),
              completion_route: Route::Responses,
              base_url_env_alias: "OPENAI_CHATGPT_API_BASE",
              account_id_env: "CHATGPT_ACCOUNT_ID",
              default_instructions: Crig::Providers::ChatGPT::DEFAULT_INSTRUCTIONS,
              instructions_env: "CHATGPT_DEFAULT_INSTRUCTIONS",
              identity: Identity.new(
                Crig::Providers::ChatGPT::DEFAULT_ORIGINATOR,
                "CHATGPT_ORIGINATOR",
                "CHATGPT_USER_AGENT",
                session_ids: true,
              ),
              responses: ResponsesQuirks.new(
                system_instructions: SystemInstructionsPlacement::AllInstructions,
                contract: ResponsesContract::Codex,
              ),
            ),
          )

          # GitHub Copilot's OpenAI-compatible routes. The editor-identity
          # envelope, the per-model route choice and the token-derived endpoint
          # are the dialect's hooks (upstream `providers/copilot/wire.rs`'s
          # `HOOKS`), so the registry's preset reaches the account's host and
          # its routes without a client.
          COPILOT_HOOKS = DialectHooks.new(
            default_endpoint: ->(token : String) { Crig::Providers::Copilot.base_url_from_token(token) },
            model_route: ->(model : String) do
              Crig::Providers::Copilot.routes_through_responses(model) ? Route::Responses : Route::Chat
            end,
            completion_envelope: ->(provider : OpenAIConfig, request : Crig::Completion::Request::CompletionRequest, headers : HTTP::Headers) do
              Crig::Providers::Copilot.default_headers(
                provider.api_key.expose,
                Crig::Providers::Copilot.request_initiator(request),
                Crig::Providers::Copilot.request_has_vision(request),
                Crig::Providers::Copilot::Intent::Panel,
              ).each { |name, value| headers[name] = value }
            end,
            # Non-conversational modality requests use panel intent and a user
            # initiator.
            modality_envelope: ->(provider : OpenAIConfig, request : HTTP::Request) do
              Crig::Providers::Copilot.default_headers(
                provider.api_key.expose,
                "user",
                false,
                Crig::Providers::Copilot::Intent::Panel,
              ).each { |name, value| request.headers[name] = value }
            end,
          )

          COPILOT = Dialect.new(
            name: "copilot",
            base_url: Crig::Providers::Copilot::GITHUB_COPILOT_API_BASE_URL,
            api_key_env: "GITHUB_COPILOT_API_KEY",
            base_url_env: "GITHUB_COPILOT_API_BASE",
            request_id_header: "x-request-id",
            quirks: Quirks.new(
              chat: Chat::Quirks.new(accepts_file_ids: false),
              hooks: COPILOT_HOOKS,
              # Verification uses token exchange rather than a dedicated
              # endpoint.
              verify_path: "",
              base_url_env_alias: "COPILOT_BASE_URL",
              # Copilot's multi-vendor route omits the usage block, so a
              # usage-less reply is legal; the rest is OpenAI's own contract.
              embedding: EmbeddingQuirks.new(requires_usage: false),
              responses: ResponsesQuirks.new(
                strict_tools_by_default: true,
                system_instructions: SystemInstructionsPlacement::InputSystemMessages,
              ),
            ),
          )

          # Cohere's Compatibility API; native Chat stays on its own wire.
          COHERE = Dialect.new(
            name: "cohere",
            base_url: "https://api.cohere.ai/compatibility/v1",
            api_key_env: "COHERE_API_KEY",
          )

          # An Ollama daemon's OpenAI-compatible API; native endpoints stay on
          # their own wires, as in pinned wire/dialects.rs::OLLAMA.
          OLLAMA = Dialect.new(
            name: "ollama",
            base_url: "http://localhost:11434/v1",
            api_key_env: "OLLAMA_API_KEY",
            quirks: Quirks.new(auth: Auth::OptionalBearer, chat: Chat::Quirks.new(rewrite: Chat::BodyRewrite::Ollama)),
          )

          # The dialect named `name`, or nil when this build has no such
          # provider.
          def self.by_name(name : String) : Dialect?
            all.find { |dialect| dialect.name == name }
          end

          # Every dialect this build knows. The regional variants
          # (`ZAI_CODING`, `MINIMAX_CHINA`, `MOONSHOT_CHINA`) share a
          # registered name with their global sibling and are not listed
          # separately.
          def self.all : Array(Dialect)
            [
              OPENAI,
              AZURE,
              DEEPSEEK,
              GROQ,
              HYPERBOLIC,
              MIRA,
              PERPLEXITY,
              TOGETHER,
              HUGGINGFACE,
              LLAMACPP,
              MISTRAL,
              OPENROUTER,
              VENICE,
              DOUBLEWORD,
              ZAI,
              MINIMAX,
              MOONSHOT,
              XIAOMIMIMO,
              XAI,
              CHATGPT,
              COPILOT,
              OLLAMA,
              COHERE,
            ]
          end
        end
      end
    end
  end
end
