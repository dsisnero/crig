module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # How a dialect rewrites the shared request before it is sent
          # (upstream `providers::openai::wire::BodyRewrite`, #2538).
          #
          # The shared conversion emits one OpenAI-compatible shape; a dialect
          # that renames a field, rejects one, or spells a value differently
          # asks for the rewrite here instead of forking the conversion.
          enum BodyRewrite
            # Send the OpenAI-compatible body unchanged.
            None
            # Groq: fold `additional_params.tools` (its compound-system native
            # tools) into `compound_custom.enabled_tools` so they do not
            # clobber the function-tool array on serialization, and replay
            # assistant turns without `reasoning_content`, which Groq rejects.
            GroqCompoundTools
            # Mistral: `any` for a forced tool choice, the choice relaxed to
            # `auto` beside a structured response format, its own content
            # chunks, `prefix` on assistant turns, and no `reasoning_content`.
            Mistral
            # DeepSeek: string-flattened content, `content: ""` on a
            # tool-call-only assistant turn, an `index` on echoed tool calls,
            # and forced tool choices suppressed unless thinking is explicitly
            # disabled.
            DeepSeek
            # OpenRouter: ephemeral `cache_control` on the system prompt when
            # prompt caching is on, the shared `reasoning_content` respelled
            # `reasoning`, and the image fidelity hint dropped.
            OpenRouter
          end
        end
      end
    end
  end
end
