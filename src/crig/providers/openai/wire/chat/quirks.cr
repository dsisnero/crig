require "./body_rewrite"
require "./routing"
require "../../../../completion/history/later_system"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # What a dialect adds to the Chat Completions wire (upstream
          # `providers::openai::wire::Quirks`, #2538): the stream behavior the
          # decoder honors and the request rules the encoder honors.
          #
          # The defaults are the baseline every compatible service is assumed
          # to share; a dialect overrides only what it was observed to differ
          # on. The OpenAI *dialect* is the one exception: it is the endpoint
          # the modern output cap was observed on.
          struct Quirks
            getter? native_finish_reason : Bool
            getter? done_without_finish_reason : Bool
            getter finishes : Hash(String, Crig::Completion::FinishReason)
            # The gateway forwards structured reasoning details (signatures,
            # encrypted blobs), not just plaintext reasoning.
            getter? reasoning_details : Bool
            # The field every assistant message carries its reasoning under,
            # empty when the turn has none (pi's
            # `requiresReasoningContentOnAssistantMessages`): DeepSeek's and
            # Xiaomi MiMo's thinking models take `reasoning_content` back on
            # every assistant message (pi).
            getter reasoning_field : String?
            # Where a system message that arrives after the conversation's own
            # leading ones goes: in place, folded into the leading one (pi's
            # default on Mistral), or as a user turn.
            getter later_system : Crig::Completion::History::LaterSystem
            # The dialect can answer a completion request with a bare JSON
            # string instead of a completion envelope (Mira).
            getter? accepts_bare_string_reply : Bool
            # Whether `completion_tokens_details.reasoning_tokens` can be
            # trusted as a part of `completion_tokens`, as OpenAI documents
            # it. A dialect whose replies report more reasoning than
            # completion leaves the count unreported (upstream #2631).
            getter? reliable_reasoning_count : Bool
            # Whether a streaming request asks for the usage chunk through
            # `stream_options`.
            getter? stream_include_usage : Bool
            # Which spelling the dialect takes for the output-token cap.
            getter output_cap : OutputCap
            # Whether `tools`/`tool_choice` reach the provider at all.
            getter? supports_tools : Bool
            # Whether `output_schema` maps to `response_format`.
            getter? supports_response_format : Bool
            # Whether `response_format` rides beside advertised tools before
            # any tool result. When false, the format is deferred until a tool
            # result exists, so it never suppresses calls.
            getter? response_format_with_tools : Bool
            # Whether this server honours an image inside a `role:"tool"`
            # message.
            getter? supports_image_tool_results : Bool
            # Whether document and file inputs may use provider file IDs.
            getter? accepts_file_ids : Bool
            # The path this dialect's completion endpoint answers on.
            getter completion_path : String
            # How the dialect addresses its model in the URL.
            getter routing : Routing
            # How the dialect rewrites the shared request before it is sent.
            getter rewrite : BodyRewrite

            def initialize(
              @native_finish_reason : Bool = false,
              @done_without_finish_reason : Bool = false,
              @finishes : Hash(String, Crig::Completion::FinishReason) = {} of String => Crig::Completion::FinishReason,
              @reasoning_details : Bool = false,
              @accepts_bare_string_reply : Bool = false,
              @reliable_reasoning_count : Bool = true,
              @stream_include_usage : Bool = true,
              @reasoning_field : String? = nil,
              @later_system : Crig::Completion::History::LaterSystem = Crig::Completion::History::LaterSystem::InPlace,
              @output_cap : OutputCap = OutputCap::Legacy,
              @supports_tools : Bool = true,
              @supports_response_format : Bool = true,
              @response_format_with_tools : Bool = false,
              @supports_image_tool_results : Bool = false,
              @accepts_file_ids : Bool = true,
              @completion_path : String = "/chat/completions",
              @routing : Routing = Routing::Path,
              @rewrite : BodyRewrite = BodyRewrite::None,
            )
            end

            # The baseline every compatible service shares: the legacy output
            # cap, tools and structured output, and the usage chunk.
            def self.compatible : self
              new
            end

            # OpenAI's own dialect: the reasoning families take
            # `max_completion_tokens`, which is the one rule the baseline does
            # not carry.
            def self.openai : self
              new(output_cap: OutputCap::OpenAiReasoningFamilies)
            end

            def self.llamacpp : self
              new(
                supports_image_tool_results: true,
                rewrite: BodyRewrite::LlamaCpp,
              )
            end

            # Moonshot rejects `json_schema` response formats and takes only
            # `auto`/`none` for a tool choice.
            def self.moonshot : self
              new(
                supports_response_format: false,
                rewrite: BodyRewrite::Moonshot,
              )
            end

            # Hugging Face's router: structured output is per model on the
            # sub-providers behind it, chat lives under the router's `/v1`,
            # and the model may be qualified for the backend it routes to.
            def self.huggingface : self
              new(
                supports_response_format: false,
                completion_path: "/v1/chat/completions",
                rewrite: BodyRewrite::HuggingFaceRouter,
              )
            end

            # Together's structured-output support is per model, so an
            # `output_schema` is never sent as `response_format`, and the chat
            # path carries its own `/v1` because the base URL is the bare host
            # (upstream `providers::openai::wire::TOGETHER`).
            def self.together : self
              new(
                supports_response_format: false,
                completion_path: "/v1/chat/completions",
              )
            end

            # v0.44 GROQ inherits the shared Chat policy. The explicit old
            # GroqCompoundTools tag remains a Phase 11 compatibility surface.
            def self.groq : self
              new
            end

            # DeepSeek rejects the
            # `json_schema` response format, rewrites its body for its own
            # content and tool-choice rules, and its thinking models take
            # `reasoning_content` back on every assistant message (pi).
            def self.deepseek : self
              new(
                supports_response_format: false,
                reasoning_field: "reasoning_content",
                rewrite: BodyRewrite::DeepSeek,
              )
            end

            # Xiaomi MiMo: every model takes `reasoning_content` back on every
            # assistant message (pi), and the rest is the baseline.
            def self.xiaomimimo : self
              new(reasoning_field: "reasoning_content")
            end

            # Mistral reports usage on its final chunk and rejects
            # `stream_options`, folds a
            # later system message into the leading one (pi's default), and
            # rewrites its body for its own content and assistant schema.
            def self.mistral : self
              new(
                stream_include_usage: false,
                completion_path: "/v1/chat/completions",
                later_system: Crig::Completion::History::LaterSystem::Leading,
                rewrite: BodyRewrite::Mistral,
              )
            end

            # Mira's gateway: rejects tools, structured output and
            # pass-through parameters, sends no usage chunk, can answer with a
            # bare JSON string, and flattens content arrays without stripping fields.
            def self.mira : self
              new(
                accepts_bare_string_reply: true,
                supports_tools: false,
                supports_response_format: false,
                stream_include_usage: false,
                completion_path: "/v1/chat/completions",
                rewrite: BodyRewrite::Mira,
              )
            end

            # Perplexity has no tool/structured-output support and reports usage
            # without a stream options chunk. Native replay shapes history before
            # its selective text-array finalizer runs.
            def self.perplexity : self
              new(
                supports_tools: false,
                supports_response_format: false,
                stream_include_usage: false,
                rewrite: BodyRewrite::Perplexity,
              )
            end

            # Hyperbolic has no tool calling, its structured-output support is
            # unverified, and native Chat inherits the no-op body rewrite.
            def self.hyperbolic : self
              new(
                supports_tools: false,
                supports_response_format: false,
                completion_path: "/v1/chat/completions",
              )
            end

            def self.openrouter : self
              new(
                native_finish_reason: true,
                reasoning_details: true,
                stream_include_usage: false,
                response_format_with_tools: true,
                accepts_file_ids: false,
                rewrite: BodyRewrite::OpenRouter,
              )
            end

            # Doubleword's replies report more reasoning tokens than
            # completion tokens, while `total_tokens` counts only the
            # completion, so the count cannot be trusted (upstream #2631).
            def self.doubleword : self
              new(reliable_reasoning_count: false)
            end

            # Azure OpenAI: the deployment is in the URL and the endpoint is
            # versioned by an `api-version` query parameter, so its target is
            # built differently from every other dialect on this wire. Its
            # credential (`api-key` or an Entra bearer) is a caller header,
            # like every dialect's.
            def self.azure : self
              new(routing: Routing::AzureDeployment)
            end

            # These quirks for a gateway whose streams omit `finish_reason`: a
            # `[DONE]` after at least one chunk ends the turn as a tool call
            # when the reply holds one and a stop otherwise. A cut-off stream
            # that still sends `[DONE]` then reads as complete, so set this only
            # for a gateway known to omit the field (upstream
            # `Quirks::done_without_finish_reason`).
            def done_without_finish_reason : self
              copy = self
              copy.done_without_finish_reason = true
              copy
            end

            protected def done_without_finish_reason=(value : Bool) : Nil
              @done_without_finish_reason = value
            end
          end
        end
      end
    end
  end
end
