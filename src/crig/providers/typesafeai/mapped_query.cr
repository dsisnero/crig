require "json"
require "../../provider_error"
require "./query"

module Crig
  module Providers
    module Typesafeai
      # A query with a typed projection of its validated answers (upstream
      # `MappedQuery<Q, F>`, #2550).
      #
      # Crystal has no closure inference for a generic result, so the mapping
      # is a typed `Proc` and the caller states the answer it receives.
      struct MappedQuery(Q, I, O)
        include Query

        # The query whose answers are projected.
        getter questions : Q
        # The projection applied to the validated answers.
        getter map : Proc(I, O)

        def initialize(@questions : Q, @map : Proc(I, O))
        end

        def questions_json : String
          @questions.questions_json
        end

        def decode(answers : JSON::Any) : O
          @map.call(@questions.decode(answers).as(I))
        end
      end
    end
  end
end
