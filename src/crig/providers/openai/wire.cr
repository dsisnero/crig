module Crig
  module Providers
    module OpenAI
      # Reasoning-issuer helpers shared by OpenAI-compatible gateways.
      # Mirrors upstream `providers/openai/wire.rs`.
      module Wire
        # Which Responses contract a dialect's endpoint speaks (upstream
        # `ResponsesContract`, #2538). The endpoint path and the instruction
        # placement are configuration rather than contract: OpenAI's contract
        # is served with all three placements.
        enum ResponsesContract
          # Standard Responses behavior.
          Openai
          # xAI's `/v1/responses`: a success may carry its error envelope as
          # the whole body, a finished call is published at
          # `output_item.done`, and native structured output does not compose
          # with tool calls.
          Xai
          # Always-streamed Codex responses with optional content type and
          # envelope fields: requests omit sampling controls, storage,
          # metadata and structured output.
          Codex
        end
      end
    end
  end
end
