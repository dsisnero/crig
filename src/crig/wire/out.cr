require "json"
require "./shared"
require "./flow"
require "../operation/call_fragment"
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
        # Every part still open closes first, in the order it opened.
        @shared.fold.close(@shared.items)
        Flow::Ended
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

      # The completion writer (upstream `Out<'id, Completion>`).

      # The wire, provider and model the reply is being folded under (upstream
      # `Out::origin`): what a decoder needs to decide whether a stored item
      # belongs to this reply. Another operation's fold states none.
      def origin : Crig::Completion::Origin
        @shared.fold.origin
      end

      # A whole content part the fold publishes as its events (upstream's
      # indexed writer `write_content`), keeping its native item.
      def content(content : Crig::Completion::AssistantContent) : Nil
        @shared.fold.write_content(@shared.items, content)
      end
    end
  end
end

require "./out/indexed"
