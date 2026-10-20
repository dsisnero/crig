require "json"
require "../completion"
require "./event"

module Crig
  module Streaming
    # One item of a completion stream relayed over a bus (upstream
    # `streaming::Relayed`, #2538): an item of the reply, or the response the
    # origin folded when the provider ended it.
    struct Relayed
      enum Kind
        Item
        Done
      end

      getter kind : Kind
      # An event, or a payload the origin's decoder did not model.
      getter item : Item(StreamEvent)?
      # The origin's response, when it ended the reply.
      getter response : Crig::Completion::CompletionResponse(JSON::Any)?

      private def initialize(
        @kind : Kind,
        @item : Item(StreamEvent)?,
        @response : Crig::Completion::CompletionResponse(JSON::Any)?,
      )
      end

      def self.item(item : Item(StreamEvent)) : self
        new(Kind::Item, item, nil)
      end

      def self.done(response : Crig::Completion::CompletionResponse(JSON::Any)) : self
        new(Kind::Done, nil, response)
      end
    end
  end
end
