require "json"

module Crig
  module Providers
    module Gemini
      module Interactions
        module Streaming
          # The native record an Interactions reply ends with (upstream
          # `interactions_api/streaming.rs::StreamingCompletionResponse`,
          # #2538): the usage the interaction reported, the resource itself, and
          # the model version the reply resolved to.
          #
          # The Interactions API has no finish reason of its own: the reply's
          # lifecycle `status` supplies it, and `interaction` is where a caller
          # reads that lifecycle. The decoder writes this record as the reply's
          # provider document.
          struct StreamingCompletionResponse
            include JSON::Serializable

            getter usage : InteractionUsage?
            getter interaction : Interaction?
            # The resolved model identifier, from `interaction.model`.
            getter model_version : String?

            def initialize(
              @usage : InteractionUsage? = nil,
              @interaction : Interaction? = nil,
              @model_version : String? = nil,
            )
            end

            def token_usage : Crig::Completion::Usage?
              (@usage || @interaction.try(&.usage)).try(&.token_usage)
            end
          end
        end
      end
    end
  end
end
