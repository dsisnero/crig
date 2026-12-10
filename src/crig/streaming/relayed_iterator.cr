require "./relayed"
require "../provider_error"

module Crig
  module Streaming
    # A streamed reply read as a bus carries it (upstream
    # `Streamed::into_relay`, #2538): each item as a `Relayed`, then the response
    # the stream folds into. A reply the provider cut short closes the relay
    # without a response; any other failure crosses the bus as its report
    # (`ProviderError::Relayed`), and a failure with no report — a decode
    # stand-in — is raised unchanged.
    #
    # It holds the reply's two calls as procs rather than being generic over the
    # stream: one instantiation per wire and transport is one more shape this
    # compiler's codegen can reject (see the porting notes in `plans/parity.md`),
    # and a box of calls is what a bus holds anyway.
    class RelayedIterator
      include Iterator(Crig::Streaming::Relayed)

      def initialize(
        @origin : Crig::Completion::Origin,
        @puller : Proc(Crig::Streaming::Item(Crig::Streaming::StreamEvent)?),
        @folder : Proc(Crig::Completion::CompletionResponse(JSON::Any)),
      )
        @finished = false
        @origin_sent = false
      end

      def next : Crig::Streaming::Relayed | Iterator::Stop
        return Iterator::Stop::INSTANCE if @finished
        unless @origin_sent
          @origin_sent = true
          return Crig::Streaming::Relayed.origin(@origin)
        end

        begin
          # A named `.nil?` test, never `if item = …` over the item struct: this
          # compiler's codegen aborts on a condition that tests a nilable struct
          # directly (`plans/parity/reference/porting-gotchas.md`).
          item = @puller.call
          unless item.nil?
            return Crig::Streaming::Relayed.item(item)
          end
        rescue error : Crig::ProviderError
          return closed(error)
        rescue error : Exception
          @finished = true
          raise error
        end

        begin
          response = @folder.call
          @finished = true
          Crig::Streaming::Relayed.done(response)
        rescue error : Crig::ProviderError
          closed(error)
        rescue error : Exception
          @finished = true
          raise error
        end
      end

      # A failure ends the relay: a truncated reply simply never folded a
      # response, and anything else crosses as its report.
      private def closed(error : Crig::ProviderError) : Iterator::Stop
        @finished = true
        return Iterator::Stop::INSTANCE if error.truncated?

        raise Crig::ProviderError.relayed(error.report)
      end
    end
  end
end
