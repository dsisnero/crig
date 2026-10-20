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

            def initialize(
              @emits_complete_single_chunk_tool_calls : Bool = false,
              @upstream_reasoning_issuer : Bool = false,
              @native_finish_reason : Bool = false,
              @reasoning_details : Bool = false,
            )
            end

            def self.openai : self
              new
            end

            def self.llamacpp : self
              new(emits_complete_single_chunk_tool_calls: true)
            end

            def self.openrouter : self
              new(
                upstream_reasoning_issuer: true,
                native_finish_reason: true,
                reasoning_details: true,
              )
            end
          end
        end
      end
    end
  end
end
