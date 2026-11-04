require "./relayed"
require "../wire/decoder"
require "../provider_error"

module Crig
  module Streaming
    # A streamed reply read as a bus carries it (upstream
    # `Streamed::into_relay`, #2538): each item as a `Relayed`, then the
    # response the stream folds into. A reply the provider cut short closes
    # the relay without a response; any other failure crosses the bus as its
    # report (`ProviderError::Relayed`), and a failure with no report — a
    # decode stand-in — is raised unchanged.
    #
    # The stream is duck-typed (`S`) so this iterator carries no reference to
    # `Streamed`'s wire parameters.
    class RelayIterator(S)
      include Iterator(Crig::Streaming::Relayed)

      def initialize(@stream : S)
        @finished = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        return Iterator::Stop::INSTANCE if @finished

        begin
          if item = @stream.next_item
            return Crig::Streaming::Relayed.item(item)
          end
        rescue Crig::Wire::TruncatedError
          @finished = true
          return Iterator::Stop::INSTANCE
        rescue error : Crig::ProviderError
          @finished = true
          raise Crig::ProviderError.relayed(error.report)
        rescue error : Exception
          @finished = true
          raise error
        end

        begin
          response = @stream.finish
          @finished = true
          Crig::Streaming::Relayed.done(response)
        rescue Crig::Wire::TruncatedError
          @finished = true
          Iterator::Stop::INSTANCE
        rescue error : Crig::ProviderError
          @finished = true
          raise Crig::ProviderError.relayed(error.report)
        rescue error : Exception
          @finished = true
          raise error
        end
      end
    end
  end
end
