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
    #
    # The relay reads through a puller rather than holding `Iterator(Relayed)`:
    # this compiler's codegen rejects the three-item `Relayed::Kind` behind that
    # iterator type (`BUG: ... has no type`), so the boxed pull is what keeps the
    # relay compiling.
    class RelayedStream < Streamed(
      Crig::Operation::Completion,
      Crig::Streaming::StreamEvent,
      Crig::Operation::Finish,
      Crig::Operation::Turn,
    )
      @next_event : Proc(Relayed | Iterator::Stop)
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
        new(-> { events.next }, shared, label)
      end

      def initialize(
        @next_event : Proc(Relayed | Iterator::Stop),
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
            @next_event.call
          rescue error : Exception
            @events_ended = true
            raise error
          end
        if event.is_a?(Iterator::Stop)
          # The origin's stream ended without folding a response: it was cut
          # short (upstream queues `ProviderError::Truncated`).
          @events_ended = true
          raise Crig::ProviderError.truncated
        end

        event = event.as(Relayed)
        if event.kind.origin?
          # The reply is from the origin the relay names, so a reply cut short
          # still states it.
          # `event.origin` is a nilable struct: test it by name, never `if x = …`.
          origin = event.origin
          @shared.fold.origin = origin unless origin.nil?
          true
        elsif event.kind.item?
          @shared.items << event.item.as(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
          true
        else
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
