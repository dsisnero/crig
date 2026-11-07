require "json"
require "../../driver/model"
require "../../provider_error"
require "./evaluation_result"
require "./jev_config"
require "./request"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # Typed evaluation on a Jev model (upstream's `Evaluate` for
      # `Model<JevConfig, T>`, #2550): validate the question set, send it as
      # one request, refuse a reply keyed by other ids, and decode the answers
      # into the query's application shape.
      module Evaluate
        # Evaluate `state` in one call and validate the typed answers.
        def self.call(model : Crig::Driver::Model(JevConfig, T), state, query : Q) forall T, Q
          raw = query.questions_json
          ids = Validation.request_ids(raw)
          request = Request.new(Validation.state(state), JSON.parse(raw), raw)
          response = model.call(request)
          unless ids == Validation.response_ids(response.answers.to_json)
            raise Crig::ProviderError.response("response question IDs differ from request")
          end
          answers = query.decode(response.answers)
          EvaluationResult(typeof(answers)).new(
            answers,
            response.model,
            response.usage,
            response.provider_request_id,
          )
        end
      end
    end
  end
end
