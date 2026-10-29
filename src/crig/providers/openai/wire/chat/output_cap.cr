module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # Which spelling a dialect takes for the output-token cap (upstream
          # `wire::OutputCap`, #2538).
          enum OutputCap
            # `max_tokens`, for every endpoint not observed to reject it.
            Legacy
            # `max_completion_tokens` for OpenAI's reasoning families, which
            # answer a `max_tokens` request with `Unsupported parameter`. The
            # wire scopes it to the model, because the same wire reaches
            # compatible servers that know only the legacy field.
            OpenAiReasoningFamilies
          end
        end
      end
    end
  end
end
