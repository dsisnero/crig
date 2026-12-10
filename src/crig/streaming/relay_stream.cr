require "../completion"
require "./relayed"

module Crig
  module Streaming
    # Procs that box another stream's pull and its close.
    #
    # These exist so that **no `Iterator(Relayed)` implementer names the module
    # type**: a program that calls `Iterator(Relayed)#next` from inside one of its
    # own implementers aborts this compiler's codegen (`BUG: ... has no type`).
    # Only a caller outside every implementer (a reply, a layer) builds these.
    module RelayPulls
      # The next relay of `events`, or nil at the end.
      def self.of(events : Iterator(Crig::Streaming::Relayed)) : Proc(Crig::Streaming::Relayed?)
        -> : Crig::Streaming::Relayed? do
          value = events.next
          value.is_a?(Iterator::Stop) ? nil : value
        end
      end

      # `events`' close, when it can be ended (a written reply's writer stops
      # when its consumer goes away).
      def self.closer(events : Iterator(Crig::Streaming::Relayed)) : Proc(Nil)
        -> { events.close if events.responds_to?(:close) }
      end
    end

    # A reply's relays as one concrete stream.
    #
    # Upstream hands the handler's `StreamEvents` on unchanged; the port wraps it
    # in this type, and that is the whole reason it exists (see `RelayPulls`).
    # Every item, failure and `close` is forwarded as it arrived.
    class RelayStream
      include Iterator(Crig::Streaming::Relayed)

      def initialize(@pull : Proc(Crig::Streaming::Relayed?), @closer : Proc(Nil)? = nil)
      end

      # One relay, or the end. A failure the inner stream raises crosses as it is.
      def next : Crig::Streaming::Relayed | Iterator::Stop
        item = @pull.call
        return Iterator::Stop::INSTANCE if item.nil?

        item
      end

      # End the inner stream where it can be ended.
      def close : Nil
        @closer.try(&.call)
      end

      def finalize
        close
      end
    end
  end
end
