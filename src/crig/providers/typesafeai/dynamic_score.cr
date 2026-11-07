require "json"
require "../../provider_error"
require "./answer"
require "./dynamic_score_answer"
require "./query"
require "./question"
require "./validation"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # A score question whose rubric is supplied at runtime (upstream
      # `DynamicScore`, #2550).
      #
      # Levels run from low to high; descriptors may be structured. The rubric
      # is validated at construction: 2 to 10 levels, each a string, object,
      # array, or null.
      struct DynamicScore
        include Query

        # The question's instructions, as the caller wrote them.
        getter instructions : JSON::Any
        # The zero-based rubric, in wire order.
        getter criteria : Array(JSON::Any)

        def initialize(@instructions : JSON::Any, @criteria : Array(JSON::Any))
        end

        # Define a runtime rubric, validating its count.
        def self.new(instructions, levels : Enumerable)
          criteria = levels.map { |description| Validation.content(description) }
          unless 2 <= criteria.size <= 10
            raise Crig::ProviderError.request("score requires 2 to 10 levels")
          end
          new(Validation.content(instructions), criteria)
        end

        # A runtime rubric (upstream `try_from_iter`).
        def self.try_from_iter(instructions, levels : Enumerable)
          new(instructions, levels)
        end

        # This question as the protocol spells it.
        def definition : Question
          Question.new(
            Question::Kind::Score,
            @instructions,
            JSON.parse(@criteria.to_json),
          )
        end

        def questions_json : String
          definition.to_json
        end

        # Validate the reply's answer for this question and read it by
        # zero-based rubric position.
        def decode(answers : JSON::Any) : DynamicScoreAnswer
          answer = Answer.from_json_value(answers)
          Validation.validate(definition, answer)
          DynamicScoreAnswer.decode(answer)
        end
      end
    end
  end
end
