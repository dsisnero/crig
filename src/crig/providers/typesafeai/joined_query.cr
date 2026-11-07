require "json"
require "../../provider_error"
require "./query"

module Crig
  module Providers
    module Typesafeai
      # Two object-shaped queries serialized into one flat request (upstream
      # `JoinedQuery<A, B>`, #2550).
      #
      # Joining does not validate: repeated ids stay in the raw text so request
      # validation can refuse them.
      struct JoinedQuery(A, B)
        include Query

        # The first query.
        getter first : A
        # The second query.
        getter second : B

        def initialize(@first : A, @second : B)
        end

        def questions_json : String
          first = body(@first.questions_json)
          second = body(@second.questions_json)
          if first.empty?
            second.empty? ? "{}" : "{#{second}}"
          else
            second.empty? ? "{#{first}}" : "{#{first},#{second}}"
          end
        end

        def decode(answers : JSON::Any)
          {
            @first.decode(select_response(@first, answers)),
            @second.decode(select_response(@second, answers)),
          }
        end

        # A child query's object without its braces.
        private def body(json : String) : String
          text = json.strip
          unless text.starts_with?('{') && text.ends_with?('}')
            raise Crig::ProviderError.request("joined queries must serialize as objects")
          end
          text[1...-1].strip
        end

        # This child's own ids, selected from the whole answer object.
        private def select_response(query, answers : JSON::Any) : JSON::Any
          definitions = JSON.parse(query.questions_json).as_h? || raise Crig::ProviderError.request(
            "joined queries must serialize as objects"
          )
          response = answers.as_h? || raise Crig::ProviderError.response(
            "answers must be an object"
          )
          selected = {} of String => JSON::Any
          definitions.each_key do |id|
            selected[id] = response[id]? || raise Crig::ProviderError.response(
              "missing answer: #{id}"
            )
          end
          JSON::Any.new(selected)
        end
      end
    end
  end
end
