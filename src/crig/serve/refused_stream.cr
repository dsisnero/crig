require "../provider_error"
require "../streaming/relayed"

module Crig
  module Serve
    # A stream whose one item is a failure (upstream's `stream::iter(vec![Err(..)])`
    # in `Reply::into_stream`): the reply could not be replayed as events, or it
    # was answered with a failure rather than an answer.
    #
    # Upstream's consumer reads that item as an `Err`; the port's relays raise a
    # failure when the item is pulled, so this stream raises instead and a second
    # read is the end. The failure is a `ProviderError` carrying the report, which
    # is how a report crosses a stream here (`Streaming::RelayedIterator`).
    class RefusedStream
      include Iterator(Crig::Streaming::Relayed)

      def initialize(@error : Crig::ProviderError)
        @pulled = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        return Iterator::Stop::INSTANCE if @pulled

        @pulled = true
        raise @error
      end
    end
  end
end
