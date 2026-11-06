require "json"

module Crig
  module Providers
    module Typesafeai
      # A question as the HTTP API spells it (upstream `types.rs::Question`).
      #
      # The instructions and criteria stay JSON: a description may be a string,
      # an object with examples, or a named struct the caller supplies, and this
      # layer must not rewrite what it was given.
      struct Question
        enum Kind
          Choice
          Score
          Noul
        end

        getter kind : Kind
        # The question's instructions, as the caller wrote them.
        getter instructions : JSON::Any
        # A choice question's alternatives, keyed by label; a score question's
        # ordered rubric; a noul question's optional true/false descriptions.
        getter criteria : JSON::Any?

        def initialize(@kind : Kind, @instructions : JSON::Any = JSON::Any.new(nil), @criteria : JSON::Any? = nil)
        end

        def self.from_json_value(value : JSON::Any) : self
          object = value.as_h
          tag = object["type"]?.try(&.as_s?) || raise Crig::ProviderError.request(
            "a question must name a type"
          )
          case tag
          when "choice"
            new(Kind::Choice, object["instructions"]? || JSON::Any.new(nil), object["criteria"]?)
          when "score"
            new(Kind::Score, object["instructions"]? || JSON::Any.new(nil), object["criteria"]?)
          when "noul"
            new(Kind::Noul, object["instructions"]? || JSON::Any.new(nil), object["criteria"]?)
          else
            raise Crig::ProviderError.request("unknown question type `#{tag}`")
          end
        end
      end
    end
  end
end
