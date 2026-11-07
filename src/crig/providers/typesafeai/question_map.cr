require "json"
require "../../provider_error"
require "./query"

module Crig
  module Providers
    module Typesafeai
      # Runtime-keyed typed queries, answered under the same keys (upstream's
      # `impl Query for BTreeMap<String, Q>`, #2550).
      #
      # Use this when the ids are dynamic but every question shares one type;
      # `DynamicQuery` is the variant whose definitions are runtime protocol
      # shapes.
      struct QuestionMap(Q)
        include Query

        # The questions keyed by their wire ids.
        getter questions : Hash(String, Q)

        def initialize(@questions : Hash(String, Q))
        end

        def questions_json : String
          JSON.build do |json|
            json.object do
              @questions.each do |id, question|
                json.field(id) { json.raw(question.questions_json) }
              end
            end
          end
        end

        def decode(answers : JSON::Any)
          object = answers.as_h? || raise Crig::ProviderError.response(
            "answers must be an object"
          )
          unless @questions.keys.sort! == object.keys.sort!
            raise Crig::ProviderError.response("response question IDs differ from request")
          end
          @questions.map do |id, question|
            answer = object[id]? || raise Crig::ProviderError.response("missing answer: #{id}")
            {id, question.decode(answer)}
          end.to_h
        end
      end
    end
  end
end
