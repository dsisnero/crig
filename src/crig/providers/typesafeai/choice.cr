require "json"
require "../../provider_error"
require "./answer"
require "./choice_answer"
require "./label"
require "./query"
require "./question"
require "./validation"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # A choice question whose answer is one of `L`'s alternatives (upstream
      # `Choice<T>`, #2550).
      #
      # The alternatives are validated at construction: 2 to 255 of them, each
      # label nonempty, unique, and round-tripping through its own wire
      # spelling. A description is a string, object, array, or nil when the
      # label needs no explanation.
      struct Choice(L)
        include Query

        # The question's instructions, as the caller wrote them.
        getter instructions : JSON::Any
        # The alternatives keyed by wire label; nil needs no explanation.
        getter criteria : Hash(String, JSON::Any?)

        def initialize(@instructions : JSON::Any, @criteria : Hash(String, JSON::Any?))
        end

        # Define fixed alternatives, validating their labels and count.
        def self.new(instructions, alternatives : Enumerable(Tuple))
          criteria = {} of String => JSON::Any?
          alternatives.each do |value, description|
            label = Label.text(value)
            unless Label.decode(L, label) == value
              raise Crig::ProviderError.request(
                "choice labels must round-trip without changing values"
              )
            end
            if label.empty? || criteria.has_key?(label)
              raise Crig::ProviderError.request(
                "choice labels must be nonempty and unique"
              )
            end
            criteria[label] = description.nil? ? nil : Validation.content(description)
          end
          unless 2 <= criteria.size <= 255
            raise Crig::ProviderError.request("choice requires 2 to 255 alternatives")
          end
          new(Validation.content(instructions), criteria)
        end

        # Runtime-supplied alternatives (upstream `try_from_iter`).
        def self.try_from_iter(instructions, alternatives : Enumerable(Tuple))
          new(instructions, alternatives)
        end

        # This question as the protocol spells it.
        def definition : Question
          criteria = JSON.build do |json|
            json.object do
              @criteria.each do |label, description|
                if description
                  json.field(label) { json.raw(description.to_json) }
                else
                  json.field(label) { json.null }
                end
              end
            end
          end
          Question.new(Question::Kind::Choice, @instructions, JSON.parse(criteria))
        end

        def questions_json : String
          definition.to_json
        end

        # Validate the reply's answer for this question and read it as `L`.
        def decode(answers : JSON::Any) : ChoiceAnswer(L)
          answer = Answer.from_json_value(answers)
          Validation.validate(definition, answer)
          ChoiceAnswer(L).decode(answer)
        end
      end
    end
  end
end
