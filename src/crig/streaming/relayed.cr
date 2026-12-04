require "json"
require "../completion"
require "./event"

module Crig
  module Streaming
    # One item of a completion stream relayed over a bus (upstream
    # `streaming::Relayed`, #2538): the origin the reply is from, an item of the
    # reply, or the response the origin folded when the provider ended it.
    class Relayed
      enum Kind
        Origin
        Item
        Done
      end

      getter kind : Kind
      # The wire, provider and model the reply is from, sent before its first
      # item so a reply cut short still knows its origin.
      getter origin : Crig::Completion::Origin?
      # An event, or a payload the origin's decoder did not model.
      getter item : Item(StreamEvent)?
      # The origin's response, when it ended the reply.
      getter response : Crig::Completion::CompletionResponse(JSON::Any)?

      private def initialize(
        @kind : Kind,
        @origin : Crig::Completion::Origin? = nil,
        @item : Item(StreamEvent)? = nil,
        @response : Crig::Completion::CompletionResponse(JSON::Any)? = nil,
      )
      end

      def self.origin(origin : Crig::Completion::Origin) : self
        new(Kind::Origin, origin: origin)
      end

      def self.item(item : Item(StreamEvent)) : self
        new(Kind::Item, item: item)
      end

      def self.done(response : Crig::Completion::CompletionResponse(JSON::Any)) : self
        new(Kind::Done, response: response)
      end
    end
  end
end
