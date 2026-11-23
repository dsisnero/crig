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
          #
          # Upstream marks this enum `#[non_exhaustive]` (#2735) so a release may
          # grow it. Crystal cannot hold that attribute, but needs no refusal arm:
          # the two exhaustive `case … in` arms in `chat_wire.cr` (`prepare` and
          # `finalize_body`) fail to compile when a rewrite is added, and the
          # compiler rejects an `else` on an exhaustive case. The guard is those
          # two cases plus `spec/crig/completion/non_exhaustive_guard_spec.cr`,
          # which walks the members.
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
            # Mira's gateway: plain `{role, content}` history, names stripped,
            # content-part arrays flattened, and pass-through parameters
            # dropped.
            Mira
            # Perplexity: plain text history with strict user/assistant
            # alternation (same-role turns merge), text-only arrays flattened.
            Perplexity
            # Hyperbolic: tool-exchange remnants stripped, content-part arrays
            # kept (its vision models need them).
            Hyperbolic
            # llama.cpp: refuse a specific-function tool choice, which
            # `llama-server` silently treats as `auto`.
            LlamaCpp
            # Moonshot: refuse a specific-function tool choice, and steer
            # `required` to `auto` with an extra user turn.
            Moonshot
            # Hugging Face's router: qualify the model for the Fireworks
            # sub-provider, which addresses models by a prefixed id.
            HuggingFaceRouter
          end
        end
      end
    end
  end
end
