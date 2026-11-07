require "json"

module Crig
  module Providers
    module Typesafeai
      # One evaluation request (upstream `types.rs::Request`): the shared state
      # every question is evaluated against, and the questions themselves.
      #
      # The questions are kept twice: parsed, and — when a caller has them — as
      # the original text. The text is what a repeated id survives in; a JSON
      # map would have collapsed it before validation could refuse it.
      struct Request
        # The shared state, evaluated independently by every question.
        getter state : JSON::Any
        # The question object, as the caller wrote it.
        getter questions : JSON::Any
        # The question object's original text, when the caller kept it.
        getter questions_raw : String?

        def initialize(
          @state : JSON::Any = JSON::Any.new(nil),
          @questions : JSON::Any = JSON::Any.new(nil),
          @questions_raw : String? = nil,
        )
        end

        # This request's fields, for a caller that wants them parsed.
        def to_object : Hash(String, JSON::Any)
          {
            "state"     => @state,
            "questions" => @questions,
          }
        end

        # Write this request's fields onto the wire body, preferring the
        # questions' original text.
        def write_fields(json : JSON::Builder) : Nil
          json.field("state") { json.raw(@state.to_json) }
          if raw = @questions_raw
            json.field("questions") { json.raw(raw) }
          else
            json.field("questions") { json.raw(@questions.to_json) }
          end
        end
      end
    end
  end
end
