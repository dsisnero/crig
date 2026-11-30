require "json"

module Crig
  module Providers
    module OpenAI
      # A classified Responses frame (upstream `ResponsesEvent`): one raw
      # stream frame (its raw bytes kept for the provider error a failure
      # states), the unary reply body, a success whose body is the provider's
      # error envelope, or the wire's terminal sentinel.
      struct ResponsesEvent
        enum Kind
          Frame
          Whole
          Failure
          Sentinel
        end

        getter kind : Kind
        # The provider's raw stream frame, when this is one.
        getter frame : JSON::Any?
        # The frame's payload verbatim, for the error a failure preserves.
        getter raw : String?
        # The unary reply body, which is the same turn stated at once.
        getter response : JSON::Any?

        private def initialize(
          @kind : Kind,
          @frame : JSON::Any? = nil,
          @raw : String? = nil,
          @response : JSON::Any? = nil,
        )
        end

        # One stream frame: its type is modeled and its fields remain raw.
        def self.frame(raw : String, frame : JSON::Any) : self
          new(Kind::Frame, frame: frame, raw: raw)
        end

        # The whole reply body, which carries no `type` discriminator because
        # it is not an event.
        def self.whole(response : JSON::Any) : self
          new(Kind::Whole, response: response)
        end

        # A success whose body is the provider's error envelope instead of a
        # response, and the stream's own bare `error` event.
        def self.failure(raw : String) : self
          new(Kind::Failure, raw: raw)
        end

        # The wire's terminal sentinel (`[DONE]`), which states nothing: the
        # provider's end is its terminal event.
        def self.sentinel : self
          new(Kind::Sentinel)
        end
      end
    end
  end
end
