require "json"
require "./streaming"

module Crig
  module Providers
    module OpenAI
      # A classified Responses frame (upstream `ResponsesEvent`): one decoded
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
        # The decoded stream frame, when this is one.
        getter chunk : StreamingCompletionChunk?
        # The frame's payload verbatim, for the error a failure preserves.
        getter raw : String?
        # The unary reply body, which is the same turn stated at once.
        getter response : CompletionResponsePayload?

        private def initialize(
          @kind : Kind,
          @chunk : StreamingCompletionChunk? = nil,
          @raw : String? = nil,
          @response : CompletionResponsePayload? = nil,
        )
        end

        # One stream frame: its type is modeled and its payload decoded.
        def self.frame(raw : String, chunk : StreamingCompletionChunk) : self
          new(Kind::Frame, chunk: chunk, raw: raw)
        end

        # The whole reply body, which carries no `type` discriminator because
        # it is not an event.
        def self.whole(response : CompletionResponsePayload) : self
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
