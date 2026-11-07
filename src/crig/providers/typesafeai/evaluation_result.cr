require "json"
require "../../completion"

module Crig
  module Providers
    module Typesafeai
      # Typed answers together with provider metadata (upstream
      # `EvaluationResult<A>`, #2550).
      struct EvaluationResult(A)
        # Answers with the structure the question set determined.
        getter answers : A
        # The model identifier the provider returned.
        getter model : String
        # Token accounting when the provider reported it.
        getter usage : Crig::Completion::Usage?
        # Transport request identifier for diagnostics.
        getter provider_request_id : String?

        def initialize(
          @answers : A,
          @model : String,
          @usage : Crig::Completion::Usage? = nil,
          @provider_request_id : String? = nil,
        )
        end
      end
    end
  end
end
