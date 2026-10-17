require "json"
require "./event"
require "../wire/opened"
require "../wire/out"
require "../wire/reply"
require "../wire/shared"
require "../wire/decoder"

module Crig
  module Streaming
    # One reply as it arrives (upstream `streaming::Streamed`, #2538): its
    # items, and the fold that has absorbed each event. It is what
    # `Driver::Model#stream` returns for every operation, and what `finish`
    # folds into the response.
    #
    # A synchronous Crystal reading of the upstream async stream: nothing is
    # read until the first `next_item`, an error ends the reply, and `finish`
    # reads the rest before folding.
    class Streamed(Op, E, EndT, F, DE, Frame, OutT)
      @shared : Crig::Wire::Shared(Op, E, EndT, F)
      @decoder : Crig::Wire::Decoder(Op, DE, Frame, OutT)
      @opening : Crig::Wire::Opening(Frame)
      @provider : String
      @frames : Iterator(Frame)?
      @done : Bool
      @eof : Bool
      @failed : Exception?

      def initialize(
        @opening : Crig::Wire::Opening(Frame),
        @shared : Crig::Wire::Shared(Op, E, EndT, F),
        @decoder : Crig::Wire::Decoder(Op, DE, Frame, OutT),
        @provider : String,
      )
        @frames = nil
        @done = false
        @eof = false
        @failed = nil
      end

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
          break if @eof
          # The frame that ends the reply may have written its last items
          # first; drain them before the stream closes.
          @eof = true unless pull_frame
        end
        @done = true
        nil
      rescue error : Exception
        @failed = error
        @done = true
        raise error
      end

      # Read the rest of the reply, then fold it with the provider's end into
      # the response. The whole body is the reply's `raw`, else the decoder's
      # record.
      def finish : Op::Response
        while next_item
        end
        end_value = @shared.end_value || raise Crig::Wire::TruncatedError.new
        @shared.fold.finish(end_value, current_reply)
      end

      # What arrived so far (upstream `Streamed::partial`): every part that
      # ended, the text taken of a text part still open, and the provider's
      # end once it arrived. Valid after an error, and before the caller read
      # to the end. Only a completion's fold holds a partial response.
      def partial : Op::Response
        end_value = @shared.end_value
        @shared.fold.partial(end_value, current_reply)
      end

      # The assistant message id the reply recorded so far (upstream
      # `Streamed::message_id`).
      def message_id : String?
        @shared.fold.message_id
      end

      # The issuer this reply's reasoning is sealed to (upstream
      # `Streamed::reasoning_issuer`).
      def reasoning_issuer : Crig::Completion::Issuer
        @shared.fold.reasoning_issuer
      end

      # What the driver learned about the reply so far.
      private def current_reply : Crig::Wire::Reply
        Crig::Wire::Reply.new(
          provider: @provider,
          raw: @shared.document || @shared.raw || JSON::Any.new(nil),
          provider_request_id: @shared.request_id,
        )
      end

      # Process one frame, or decide at EOF. Returns whether the reply is
      # still open.
      private def pull_frame : Bool
        ensure_open
        if frames = @frames
          frame = frames.next
          unless frame.is_a?(Iterator::Stop)
            step(frame)
            return @shared.end_value.nil?
          end
        end
        flow = @decoder.eof(Crig::Wire::Out(Op, E, EndT, F).new(@shared))
        raise Crig::Wire::TruncatedError.new if flow.more?
        false
      end

      private def step(frame : Frame) : Nil
        item = Crig::Driver.triage(@decoder.classify(frame))
        writer = Crig::Wire::Out(Op, E, EndT, F).new(@shared)
        if item.kind.event?
          @decoder.decode(item.event.as(DE), writer)
        else
          writer.unknown(item.unknown.as(UnknownPayload))
        end
      end

      private def ensure_open : Nil
        return unless @frames.nil?
        opened = @opening.open
        @shared.request_id = opened.request_id
        @shared.document = opened.document
        @shared.route = opened.route || ""
        @frames = opened.frames.each
      end
    end
  end
end
