module Crig::Completion
  # A byte range validated against its text by Text#span or the fold.
  struct Span
    include JSON::Serializable
    getter start : UInt64
    getter end : UInt64

    protected def initialize(@start : UInt64, @end : UInt64)
    end

    def self.checked(text : String, start : UInt64, finish : UInt64) : self?
      return unless start <= finish && finish <= text.bytesize.to_u64
      return unless boundary?(text, start) && boundary?(text, finish)
      new(start, finish)
    end

    private def self.boundary?(text : String, offset : UInt64) : Bool
      offset == text.bytesize.to_u64 || (text.to_slice[offset.to_i] & 0xc0) != 0x80
    end

    def range : Range(UInt64, UInt64)
      @start...@end
    end
  end
end
