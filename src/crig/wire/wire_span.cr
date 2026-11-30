require "./span_unit"
require "../completion/span"

module Crig::Wire
  struct WireSpan
    property start : UInt64
    property end : UInt64
    property unit : SpanUnit
    property quoted : String? = nil

    def initialize(start : Int, finish : Int, @unit : SpanUnit)
      @start = start.to_u64
      @end = finish.to_u64
    end

    def quoted(text : String) : self
      copy = self
      copy.quoted = text
      copy
    end

    # Resolution belongs to the fold; decoders only state the provider's unit.
    def resolve(text : String) : Crig::Completion::Span?
      start = byte_offset(text, @start)
      finish = byte_offset(text, @end)
      return unless start && finish
      span = Crig::Completion::Span.checked(text, start, finish)
      return unless span
      if quoted = @quoted
        return unless text.byte_slice(start.to_i, (finish - start).to_i) == quoted
      end
      span
    end

    private def byte_offset(text : String, offset : UInt64) : UInt64?
      return offset if @unit.bytes?
      seen = 0_u64
      at = 0_u64
      text.each_char do |char|
        return at if seen == offset
        return if seen > offset
        seen += @unit.chars? || char.ord <= 0xffff ? 1_u64 : 2_u64
        at += char.bytesize
      end
      at if seen == offset
    end
  end
end
