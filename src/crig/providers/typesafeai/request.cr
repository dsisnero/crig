require "json"

module Crig
  module Providers
    module Typesafeai
      # One evaluation request (upstream `types.rs::Request`): the shared state
      # every question is evaluated against, and the questions themselves.
      #
      # The questions stay JSON rather than a typed tree: a duplicate key must
      # survive to validation, and a named struct may supply the shape. The
      # typed constructors (`questions.rs`) are a later slice; this is the
      # protocol.
      struct Request
        # The shared state, evaluated independently by every question.
        getter state : JSON::Any
        # The question object, kept as the caller wrote it.
        getter questions : JSON::Any

        def initialize(@state : JSON::Any = JSON::Any.new(nil), @questions : JSON::Any = JSON::Any.new(nil))
        end

        # This request's fields, for the body the wire builds.
        def to_object : Hash(String, JSON::Any)
          {
            "state"     => @state,
            "questions" => @questions,
          }
        end
      end
    end
  end
end
