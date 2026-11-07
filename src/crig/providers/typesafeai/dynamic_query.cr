require "json"
require "../../provider_error"
require "./answer"
require "./query"
require "./question"
require "./validation"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # Runtime-defined questions with runtime-keyed answers (upstream
      # `DynamicQuery`, #2550). Choose this explicitly when the application
      # cannot know the question set at compile time.
      struct DynamicQuery
        include Query

        # The definitions keyed by their wire ids.
        getter definitions : Hash(String, Question)

        def initialize(@definitions : Hash(String, Question))
          if @definitions.empty?
            raise Crig::ProviderError.request("at least one question is required")
          end
          @definitions.each do |id, question|
            Validation.validate_definition(id, question)
          end
        end

        def questions_json : String
          JSON.build do |json|
            json.object do
              @definitions.each do |id, question|
                json.field(id) { json.raw(question.to_json) }
              end
            end
          end
        end

        def decode(answers : JSON::Any) : Hash(String, Answer)
          object = answers.as_h? || raise Crig::ProviderError.response(
            "answers must be an object"
          )
          unless @definitions.keys.sort! == object.keys.sort!
            raise Crig::ProviderError.response("response question IDs differ from request")
          end
          @definitions.map do |id, question|
            raw = object[id]? || raise Crig::ProviderError.response("missing answer: #{id}")
            answer = Answer.from_json_value(raw)
            Validation.validate(question, answer)
            {id, answer}
          end.to_h
        end
      end
    end
  end
end
