require "json"
require "../../provider_error"
require "./answer"
require "./noul_answer"
require "./query"
require "./question"
require "./validation"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # A yes/no question whose answer is a probability of yes (upstream
      # `Noul`, #2550). Criteria are optional; when supplied they clarify both
      # outcomes.
      struct Noul
        include Query

        # The question's instructions, as the caller wrote them.
        getter instructions : JSON::Any
        # The two outcomes keyed by "true" and "false", when supplied.
        getter criteria : Hash(String, JSON::Any)?

        def initialize(@instructions : JSON::Any, @criteria : Hash(String, JSON::Any)? = nil)
        end

        # Define a statement or question for which a high probability means
        # yes.
        def self.new(instructions)
          new(Validation.content(instructions), nil)
        end

        # Clarify both outcomes with strings, objects, arrays, or null.
        def criteria(yes, no) : Noul
          Noul.new(@instructions, {
            "true"  => Validation.content(yes),
            "false" => Validation.content(no),
          })
        end

        # This question as the protocol spells it.
        def definition : Question
          criteria = @criteria.try { |entries| JSON.parse(entries.to_json) }
          Question.new(Question::Kind::Noul, @instructions, criteria)
        end

        def questions_json : String
          definition.to_json
        end

        # Validate the reply's answer for this question.
        def decode(answers : JSON::Any) : NoulAnswer
          answer = Answer.from_json_value(answers)
          Validation.validate(definition, answer)
          NoulAnswer.decode(answer)
        end
      end
    end
  end
end
