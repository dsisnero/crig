require "json"
require "./shared"
require "./flow"
require "../streaming/event"

module Crig
  module Wire
    # Where a decoder writes one reply (upstream `wire::Out`, #2538).
    #
    # The Rust `'id` brand that ties a writer, and every part handle it hands
    # out, to one reply has no Crystal equivalent: the GC owns the handles, so
    # a writer is a plain value here (documented divergence).
    class Out(Op, E, EndT, F)
      def initialize(@shared : Shared(Op, E, EndT, F))
      end

      # End the reply with what the provider sent at its end. Nothing is
      # written after it.
      def end(end_value : EndT) : Flow
        @shared.end_value = end_value
        Flow::Ended
      end

      # Record the reply's provider document, the response's `raw`.
      def raw(document : JSON::Any) : Nil
        @shared.raw = document
      end

      # A payload the provider sent that this decoder does not model. It
      # reaches the consumer as an unknown item.
      def unknown(payload : Streaming::UnknownPayload) : Nil
        @shared.items << Streaming::Item(E).unknown(payload)
      end

      # One event of the reply.
      def event(event : E) : Nil
        @shared.items << Streaming::Item(E).event(event)
      end
    end
  end
end
