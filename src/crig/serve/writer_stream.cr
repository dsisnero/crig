require "../error_report"
require "../provider_error"
require "../streaming/relayed"

module Crig
  module Serve
    # The consumer's side of a written reply (upstream `Reply::written`'s
    # `poll_fn` receiver, #2538): it pulls what the writing side sent and stops
    # when that side is done.
    #
    # A written reply can carry an in-band failure where a relayed one raises at
    # the encoder: upstream sends `Err(report)` as the consumer's last item, and
    # the port's streams carry failures by raising, so the report crosses here as
    # `ProviderError::Relayed` at the position it was sent.
    #
    # The writing side is a fiber, so "the consumer went away" needs stating:
    # `Reply#consume`'s `ensure` (or `#close` directly) is upstream's dropped
    # receiver, and the channel's close is what ends a writer blocked on a send.
    class WriterStream
      include Iterator(Crig::Streaming::Relayed)

      # What the writing side sends: the reply's items, or the failure that ends
      # it.
      alias Events = Channel(Crig::Streaming::Relayed | Crig::ErrorReport)

      def initialize(@events : Events)
        @done = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        return Iterator::Stop::INSTANCE if @done

        item = @events.receive?
        if item.nil?
          @done = true
          return Iterator::Stop::INSTANCE
        end

        case item
        when Crig::ErrorReport
          @done = true
          raise Crig::ProviderError.relayed(item)
        else
          item
        end
      end

      # The consumer stopped pulling: close the writing side, so a writer blocked
      # on its next item raises `SinkClosed` and ends (upstream drops the receiver
      # and the writing future together). Idempotent, and what `Reply#consume`
      # runs from `ensure`, so a scope that raises still ends the writer.
      def close : Nil
        @done = true
        @events.close unless @events.closed?
      end

      # A dropped stream is a closed one, best effort (see `#close`).
      def finalize
        close
      end
    end
  end
end
