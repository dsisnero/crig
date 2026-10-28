module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # The Chat Completions stream behavior a dialect adds (upstream
          # `providers::openai::wire::Quirks`, #2538): whether one chunk can
          # state a whole tool call, and whether reasoning belongs to an
          # upstream family behind a gateway.
          struct Quirks
            # A chunk whose tool call already carries a name and non-empty
            # arguments states the whole call (llama.cpp).
            getter? emits_complete_single_chunk_tool_calls : Bool
            # The gateway forwards its upstream's own finish reason and
            # reasoning family (OpenRouter).
            getter? upstream_reasoning_issuer : Bool
            getter? native_finish_reason : Bool
            # The gateway forwards structured reasoning details (signatures,
            # encrypted blobs), not just plaintext reasoning.
            getter? reasoning_details : Bool
            # The dialect can answer a completion request with a bare JSON
            # string instead of a completion envelope (Mira).
            getter? accepts_bare_string_reply : Bool
            # Whether `completion_tokens_details.reasoning_tokens` can be
            # trusted as a part of `completion_tokens`, as OpenAI documents
            # it. A dialect whose replies report more reasoning than
            # completion leaves the count unreported (upstream #2631).
            getter? reliable_reasoning_count : Bool

            def initialize(
              @emits_complete_single_chunk_tool_calls : Bool = false,
              @upstream_reasoning_issuer : Bool = false,
              @native_finish_reason : Bool = false,
              @reasoning_details : Bool = false,
              @accepts_bare_string_reply : Bool = false,
              @reliable_reasoning_count : Bool = true,
            )
            end

            def self.openai : self
              new
            end

            def self.llamacpp : self
              new(emits_complete_single_chunk_tool_calls: true)
            end

            # Mira's gateway: rejects tools and structured output, and can
            # answer with a bare JSON string.
            def self.mira : self
              new(accepts_bare_string_reply: true)
            end

            def self.openrouter : self
              new(
                upstream_reasoning_issuer: true,
                native_finish_reason: true,
                reasoning_details: true,
              )
            end

            # Doubleword's replies report more reasoning tokens than
            # completion tokens, while `total_tokens` counts only the
            # completion, so the count cannot be trusted (upstream #2631).
            def self.doubleword : self
              new(reliable_reasoning_count: false)
            end
          end
        end
      end
    end
  end
end
