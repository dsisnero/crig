require "json"
require "./event"
require "./relayed"
require "./relayed_iterator"
require "../observe/adapter_context"
require "../observe/adapter_ending"
require "../wire/reply"
require "../wire/shared"

module Crig
  module Streaming
    # One reply as it arrives (upstream `streaming::Streamed`, #2538): its
    # items, and the fold that has absorbed each event. It is what
    # `Driver::Model#stream` returns for every operation, and what `finish`
    # folds into the response.
    #
    # A synchronous Crystal reading of the upstream async stream: nothing is
    # read until the first `next_item`, an error ends the reply, and `finish`
    # reads the rest before folding. The reply's source is supplied by the
    # concrete stream: a wire's frames (`WireStreamed`), or the items another
    # fold wrote (`RelayedStream`).
    abstract class Streamed(Op, E, EndT, F)
      @shared : Crig::Wire::Shared(Op, E, EndT, F)
      @provider : String
      @done : Bool
      @source_ended : Bool
      @failed : Exception?
      # The reply's document, recorded once it ends (upstream `Streamed`'s
      # `raw`): a reply still open states none.
      @document : JSON::Any?

      def initialize(
        @shared : Crig::Wire::Shared(Op, E, EndT, F),
        @provider : String,
        @observation : Crig::Observe::AdapterContext? = nil,
        @api : String? = nil,
      )
        @done = false
        @source_ended = false
        @failed = nil
        @document = nil
        @frames_pulled = 0
      end

      # How many frames this reply read: the EOF ending's count, never a guess.
      property frames_pulled : Int32

      # The provider the reply is from, or the label a relay was given.
      getter provider : String

      # The next item of the reply, or `nil` once it ended. An error ends the
      # stream and is raised.
      def next_item : Item(E)?
        raise @failed.as(Exception) if @failed
        return if @done
        loop do
          if item = @shared.items.shift?
            if item.kind.event? && (event = item.event)
              @shared.fold.absorb(event.as(E))
            end
            return item
          end
          # The frame that ends the reply may have written its last items
          # first; drain them before the stream closes.
          break if @source_ended
          @source_ended = true unless pull
        end
        @done = true
        capture_document
        close_attempt(end_ending)
        nil
      rescue error : Exception
        @failed = error
        @done = true
        # A reply cut short or failed still states what arrived.
        capture_document
        close_attempt(error_ending(error))
        raise error
      end

      # The ending a failure states. A reply whose transport ran out before the
      # provider's terminal record is the EOF ending, not a failure of the
      # attempt: the send itself completed.
      private def error_ending(error : Exception) : Crig::Observe::AdapterEnding
        if error.is_a?(Crig::ProviderError) && error.truncated?
          return Crig::Observe::AdapterEnding.eof(frames_pulled)
        end

        Crig::Observe::AdapterEnding.for(error)
      end

      # How this reply ended when its source ran out: the provider's terminal
      # record if it arrived, otherwise the transport's end.
      private def end_ending : Crig::Observe::AdapterEnding
        if @shared.end_value
          Crig::Observe::AdapterEnding.terminal
        else
          Crig::Observe::AdapterEnding.eof(frames_pulled)
        end
      end

      # Close the attempt that opened this reply, if the call was observed. The
      # first path to the end closes it; a later read is the same closed reply.
      private def close_attempt(ending : Crig::Observe::AdapterEnding) : Nil
        @observation.try(&.finish(ending))
      end

      # Read the rest of the reply, then fold it with the provider's end into
      # the response. A relayed reply whose origin already folded a response
      # returns that response. The whole body is the reply's `raw`, else the
      # decoder's record.
      def finish : Op::Response
        while next_item
        end
        # A named `.nil?` test, never `if response = …`: a completion response is
        # a struct, and a condition testing a nilable one directly aborts this
        # compiler's codegen (`plans/parity/reference/porting-gotchas.md`).
        response = stored_response
        unless response.nil?
          return response.as(Op::Response)
        end
        end_value = @shared.end_value || raise Crig::ProviderError.truncated
        @shared.fold.finish(end_value, current_reply)
      end

      def each_item(& : Item(E) ->) : Nil
        loop do
          item = next_item
          break if item.nil?

          yield item
        end
      end

      # What arrived so far (upstream `Streamed::partial`): every part that
      # ended, the text taken of a text part still open, and the provider's
      # end once it arrived. Valid after an error, and before the caller read
      # to the end. Only a completion's fold holds a partial response.
      def partial : Op::Response
        response = stored_response
        unless response.nil?
          return response.as(Op::Response)
        end
        end_value = @shared.end_value
        {% if Op == Crig::Operation::Completion %}
          @shared.fold.partial(end_value, current_reply, @failed)
        {% else %}
          @shared.fold.partial(end_value, current_reply)
        {% end %}
      end

      # This stream as a bus carries it (upstream `Streamed::into_relay`): its
      # items, then the response it folds into. A reply the provider cut short
      # closes the relay without a response; any other error is raised, which
      # ends the relay. Upstream hands out an owned stream and yields its
      # errors as items; Crystal reads through a shared stream and raises
      # (documented divergence).
      # Who the reply is from, for the bus: a completion's fold owns its
      # origin, so a relayed reply states it before its first item.
      def fold_origin : Crig::Completion::Origin
        {% if Op == Crig::Operation::Completion %}
          @shared.fold.origin
        {% else %}
          raise "only a completion's reply states an origin"
        {% end %}
      end

      def into_relay : Iterator(Relayed)
        RelayedIterator.new(
          fold_origin,
          -> { next_item },
          -> { finish.as(Crig::Completion::CompletionResponse(JSON::Any)) },
        )
      end

      # Pull one unit from the reply's source into the shared state. Returns
      # whether the reply may still have more.
      abstract def pull : Bool

      # The response a relayed origin folded, when one arrived. A wire-backed
      # stream has none.
      protected def stored_response : Nil
        nil
      end

      # What the driver learned about the reply so far.
      private def current_reply : Crig::Wire::Reply
        Crig::Wire::Reply.new(
          provider: @provider,
          raw: @document || JSON::Any.new(nil),
          provider_request_id: @shared.request_id,
          api: @api,
        )
      end

      # The reply's provider document (upstream's reassembler `finish`, recorded
      # once the reply ends): the transport's whole body when it reported one,
      # else what the wire rebuilt from the frames.
      protected def reply_document : JSON::Any
        @shared.document || JSON::Any.new(nil)
      end

      # Record the reply's document, once: the first end — finished, cut or
      # failed — is the one whose document the reply states.
      private def capture_document : Nil
        @document ||= reply_document
      end
    end
  end
end
