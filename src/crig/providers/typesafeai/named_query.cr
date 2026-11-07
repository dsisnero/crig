require "json"
require "../../provider_error"
require "./query"

module Crig
  module Providers
    module Typesafeai
      # A standalone question serialized under a runtime id (upstream
      # `NamedQuery<Q>`, #2550).
      struct NamedQuery(Q)
        include Query

        # The wire id the reply keys this answer by.
        getter id : String
        # The question itself.
        getter question : Q

        def initialize(@id : String, @question : Q)
        end

        def questions_json : String
          JSON.build do |json|
            json.object do
              json.field(@id) { json.raw(@question.questions_json) }
            end
          end
        end

        def decode(answers : JSON::Any)
          object = answers.as_h? || raise Crig::ProviderError.response(
            "answers must be an object"
          )
          unless object.size == 1
            raise Crig::ProviderError.response("response question IDs differ from request")
          end
          selected = object[@id]? || raise Crig::ProviderError.response(
            "missing answer: #{@id}"
          )
          @question.decode(selected)
        end
      end
    end
  end
end
