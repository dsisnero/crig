require "json"
require "../../provider_error"
require "./question"
require "./validation"

module Crig
  module Providers
    module Typesafeai
      # Question-definition validation and wire-id inspection (upstream
      # `questions.rs`'s `validate_definition`/`content`/`state`/`question_id`
      # and `validation.rs`, #2550).
      #
      # The id scan reads the object one key at a time, so a repeated id is
      # observable: a parsed `Hash` would have collapsed it already.
      module Validation
        # A question id: nonempty (upstream `question_id`).
        def self.question_id(id : String) : String
          if id.empty?
            raise Crig::ProviderError.request("question ID cannot be empty")
          end
          id
        end

        # Instructions or a description: a string, object, array, or null
        # (upstream `content`).
        def self.content(value : JSON::Any) : JSON::Any
          raw = value.raw
          return value if raw.nil? || raw.is_a?(String) || raw.is_a?(Hash) || raw.is_a?(Array)

          raise Crig::ProviderError.request(
            "question content must be a string, object, array, or null"
          )
        end

        # Instructions or a description, from any value that serializes.
        def self.content(value) : JSON::Any
          content(JSON.parse(value.to_json))
        end

        # The shared evaluation state: content that is not null (upstream
        # `state`).
        def self.state(value) : JSON::Any
          state = content(value)
          if state.raw.nil?
            raise Crig::ProviderError.request("state cannot be null")
          end
          state
        end

        # Refuse a question definition the wire cannot carry (upstream
        # `validate_definition`): a choice needs 2 to 255 described
        # alternatives, a score 2 to 10 described levels, and a noul's
        # optional criteria exactly the two outcomes.
        def self.validate_definition(id : String, question : Question) : Nil
          question_id(id)
          content(question.instructions)

          case question.kind
          when .choice?
            validate_choice_definition(question)
          when .score?
            validate_score_definition(question)
          when .noul?
            validate_noul_definition(question)
          end
        end

        private def self.validate_choice_definition(question : Question) : Nil
          criteria = question.criteria.try(&.as_h?) || raise Crig::ProviderError.request(
            "a choice question requires criteria"
          )
          labels = criteria.each_key.all? { |label| !label.empty? }
          unless 2 <= criteria.size <= 255 && labels
            raise Crig::ProviderError.request("choice requires 2 to 255 nonempty labels")
          end
          criteria.each_value { |description| content(description) }
        end

        private def self.validate_score_definition(question : Question) : Nil
          levels = question.criteria.try(&.as_a?) || raise Crig::ProviderError.request(
            "a score question requires criteria"
          )
          unless 2 <= levels.size <= 10
            raise Crig::ProviderError.request("score requires 2 to 10 levels")
          end
          levels.each { |description| content(description) }
        end

        private def self.validate_noul_definition(question : Question) : Nil
          criteria = question.criteria
          return unless criteria

          entries = criteria.as_h? || raise Crig::ProviderError.request(
            "Noul criteria require true and false descriptions"
          )
          unless entries.size == 2 && entries.has_key?("true") && entries.has_key?("false")
            raise Crig::ProviderError.request(
              "Noul criteria require true and false descriptions"
            )
          end
          entries.each_value { |description| content(description) }
        end

        # The question ids a request carries, refusing empties, repeats and
        # invalid definitions (upstream `request_ids`). The raw text must be
        # the question object itself, not a re-serialized map.
        def self.request_ids(raw : String) : Set(String)
          ids = object_ids(raw, request: true)
          if ids.empty?
            raise Crig::ProviderError.request("at least one question is required")
          end
          ids
        end

        # The answer ids a reply carries, refusing empties and repeats
        # (upstream `response_ids`).
        def self.response_ids(raw : String) : Set(String)
          object_ids(raw, request: false)
        end

        # The object's keys, read in order with a repeated key preserved.
        private def self.object_ids(raw : String, request : Bool) : Set(String)
          ids = Set(String).new
          parser = JSON::PullParser.new(raw)
          parser.read_object do |id|
            if id.empty? || ids.includes?(id)
              raise ids_error(request, "question IDs must be nonempty and unique")
            end
            ids << id
            value = parser.read_raw
            if request
              validate_definition(id, Question.from_json_value(JSON.parse(value)))
            end
          end
          unless parser.kind.eof?
            raise ids_error(request, "unexpected characters after the question object")
          end
          ids
        rescue error : JSON::ParseException
          raise ids_error(request, error.message || "invalid JSON")
        end

        private def self.ids_error(request : Bool, message : String) : Crig::ProviderError
          request ? Crig::ProviderError.request(message) : Crig::ProviderError.response(message)
        end
      end
    end
  end
end
