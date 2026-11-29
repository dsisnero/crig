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
            # DeepSeek: remove a forced tool choice while thinking is enabled.
            # Without an explicit mode, only `deepseek-chat` defaults it off.
            DeepSeek
            # OpenRouter's native body is unchanged. The legacy prompt-caching
            # knob still adds its system marker pending Phase 11 retirement;
            # old typed compatibility paths retain their message rewrites.
            OpenRouter
            # Mira's gateway: plain `{role, content}` history, names stripped,
            # content-part arrays flattened, and pass-through parameters
            # dropped.
            Mira
            # Perplexity: flatten only arrays whose parts all have type `text`.
            # Native finalization leaves roles and every other field unchanged.
            Perplexity
            # Legacy Hyperbolic compatibility: strip tool-exchange remnants and
            # keep content arrays. The configured native dialect uses None.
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
