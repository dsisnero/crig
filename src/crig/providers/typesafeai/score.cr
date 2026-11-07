require "json"
require "../../provider_error"
require "./answer"
require "./query"
require "./question"
require "./score_answer"
require "./validation"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # A score question with a statically known, ordered rubric (upstream
      # `Score<L>`, #2550).
      #
      # Array order determines the zero-based wire positions; the variants'
      # own values and ordering do not. The rubric is validated at
      # construction: 2 to 10 levels, each variant unique and each description
      # a string, object, array, or null.
      struct Score(L)
        include Query

        # The question's instructions, as the caller wrote them.
        getter instructions : JSON::Any
        # The zero-based rubric, in wire order.
        getter criteria : Array(JSON::Any)
        # The rubric's variants, in wire order.
        getter levels : Array(L)

        def initialize(
          @instructions : JSON::Any,
          @criteria : Array(JSON::Any),
          @levels : Array(L),
        )
        end

        # Define an ordered, typed rubric.
        def self.new(instructions, levels : Enumerable(Tuple))
          variants = [] of L
          criteria = [] of JSON::Any
          levels.each do |variant, description|
            level = variant.as(L)
            if variants.includes?(level)
              raise Crig::ProviderError.request("score levels must be unique")
            end
            variants << level
            criteria << Validation.content(description)
          end
          unless 2 <= criteria.size <= 10
            raise Crig::ProviderError.request("score requires 2 to 10 levels")
          end
          new(Validation.content(instructions), criteria, variants)
        end

        # A typed rubric from a runtime collection (upstream `try_from_iter`).
        def self.try_from_iter(instructions, levels : Enumerable(Tuple))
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

        # Validate the reply's answer for this question and read its
        # probabilities as the rubric's variants.
        def decode(answers : JSON::Any) : ScoreAnswer(L)
          answer = Answer.from_json_value(answers)
          Validation.validate(definition, answer)
          ScoreAnswer(L).decode(answer, @levels)
        end
      end
    end
  end
end
