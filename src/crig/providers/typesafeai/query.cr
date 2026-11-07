require "json"

module Crig
  module Providers
    module Typesafeai
      # A typed Jev query (upstream `rig-typesafeai/src/questions.rs`'s `Query`,
      # #2550): a question set that serializes to the wire's question object
      # and validates a recorded answer object into application answers.
      #
      # Crystal has no associated types, so the two halves are named rather
      # than typed: `questions_json` is the exact object the request carries,
      # and `decode` returns its own validated answer shape. `named`, `join`
      # and `map` compose queries; they live in `query_composition.cr`.
      module Query
        # The question object this query sends, as JSON text. Raw text, not a
        # parsed map, so a duplicate id survives to request validation.
        abstract def questions_json : String

        # Validate a recorded answer object and convert it to this query's
        # answer shape. `answers` is the reply's whole answer object, so each
        # composite selects its own ids.
        abstract def decode(answers : JSON::Any)
      end
    end
  end
end
