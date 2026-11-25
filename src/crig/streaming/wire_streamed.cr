require "json"
require "./streamed"
require "../wire/opened"
require "../wire/out"
require "../wire/decoder"

module Crig
  module Streaming
    # A reply read from a wire's frames (upstream `streaming::Streamed` when
    # the driver opens a transport, #2538): the opening is lazy, the decoder
    # classifies and decodes one frame at a time, and EOF ends the reply.
    class WireStreamed(Op, E, EndT, F, DE, Frame, OutT) < Streamed(Op, E, EndT, F)
      @decoder : Crig::Wire::Decoder(Op, DE, Frame, OutT)
      @opening : Crig::Wire::Opening(Frame)
      @frames : Iterator(Frame)?

      def initialize(
        @opening : Crig::Wire::Opening(Frame),
        shared : Crig::Wire::Shared(Op, E, EndT, F),
        @decoder : Crig::Wire::Decoder(Op, DE, Frame, OutT),
        provider : String,
        observation : Crig::Observe::AdapterContext? = nil,
        @reassemble : Crig::Wire::Document::Reassemble(Frame) = Crig::Wire::Document::Unreassembled(Frame).new,
        api : String? = nil,
      )
        super(shared, provider, observation, api)
        @frames = nil
      end

      # Process one frame, or decide at EOF. Returns whether the reply is
      # still open.
      def pull : Bool
        ensure_open
        if frames = @frames
          frame = frames.next
          unless frame.is_a?(Iterator::Stop)
            self.frames_pulled = frames_pulled + 1
            step(frame)
            return @shared.end_value.nil?
          end
        end
        flow = @decoder.eof(Crig::Wire::Out(Op, E, EndT, F).new(@shared))
        raise Crig::ProviderError.truncated if flow.more?
        false
      end

      private def step(frame : Frame) : Nil
        # The wire's reassembler sees the frame before the decoder reads it, as
        # it does on the unary path.
        @reassemble.absorb(frame)
        item = Crig::Driver.triage(@decoder.classify(frame))
        writer = Crig::Wire::Out(Op, E, EndT, F).new(@shared)
        if item.kind.event?
          @decoder.decode(item.event.as(DE), writer)
        else
          writer.unknown(item.unknown.as(UnknownPayload))
        end
      end

      # The transport's whole body wins; else the wire's rebuild; else the
      # decoder's interim record (`plans/v44.md` Phase 5 retires that fallback as
      # each family's rebuild lands).
      protected def reply_document : JSON::Any
        document = @shared.document
        return document if document

        rebuilt = @reassemble.finish
        return rebuilt unless rebuilt.raw.nil?

        @shared.raw || JSON::Any.new(nil)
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
