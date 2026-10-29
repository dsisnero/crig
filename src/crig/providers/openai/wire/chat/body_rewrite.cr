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
          end
        end
      end
    end
  end
end
