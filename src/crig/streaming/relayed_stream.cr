require "json"
require "./streamed"
require "./relayed"
require "../operation/completion"

module Crig
  module Streaming
    # A completion stream relayed over a bus (upstream
    # `Streamed<Completion>::relay`, #2538): the relay carries its origin's
    # items, and the response the origin folded when it ended.
    #
    # Upstream constructs `Streamed<Completion>` directly; Crystal's `Streamed`
    # is generic over the wire's frame and decoder types, which a relay has
    # none of, so the relay is its own stream class (documented divergence).
    class RelayedStream < Streamed(
      Crig::Operation::Completion,
      Crig::Streaming::StreamEvent,
      Crig::Operation::Finish,
      Crig::Operation::Turn,
    )
      @events : Iterator(Relayed)
      @events_ended : Bool
      @response : Crig::Completion::CompletionResponse(JSON::Any)?

      # A stream of the events an origin relays under `label`. A relay that
      # ends without the origin's response was cut short.
      def self.relay(label : String, events : Iterator(Relayed)) : self
        fold = Crig::Operation::Turn.relayed(label)
        shared = Crig::Wire::Shared(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        ).new(fold)
        new(events, shared, label)
      end

      def initialize(
        @events : Iterator(Relayed),
        shared : Crig::Wire::Shared(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        ),
        label : String,
      )
        super(shared, label)
        @events_ended = false
        @response = nil
      end

      def pull : Bool
        return false if @events_ended

        event =
          begin
            @events.next
          rescue error : Exception
            @events_ended = true
            raise error
          end
        if event.is_a?(Iterator::Stop)
          # The origin's stream ended without folding a response: it was cut
          # short (upstream queues `ProviderError::Truncated`).
          @events_ended = true
          raise Crig::Wire::TruncatedError.new
        end

        case event.kind
        in .item?
          @shared.items << event.item.as(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
          true
        in .done?
          @response = event.response
          @events_ended = true
          false
        end
      end

      protected def stored_response : Crig::Completion::CompletionResponse(JSON::Any)?
        @response
      end
    end
  end
end
