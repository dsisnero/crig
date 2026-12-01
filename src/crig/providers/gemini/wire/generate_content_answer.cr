module Crig::Providers::Gemini::Wire
  # Answer-only blocks and byte positions used by candidate-level citations.
  class GenerateContentAnswer
    getter blocks = [] of {UInt64, String}

    def open(index : UInt64, text : String) : Nil
      @blocks << {index, text}
    end

    def push(index : UInt64, text : String) : UInt64?
      position = @blocks.index { |block| block[0] == index } || return
      held = @blocks[position][1]
      @blocks[position] = {index, held + text}
      held.bytesize.to_u64
    end

    def locate(position : UInt64) : {UInt64, UInt64}?
      start = 0_u64
      @blocks.each do |index, text|
        return {index, position - start} if position >= start && position - start < text.bytesize.to_u64
        start += text.bytesize.to_u64
      end
      nil
    end

    def absolute(index : UInt64, offset : UInt64) : UInt64?
      start = 0_u64
      @blocks.each do |position, text|
        return GenerateContentCitations.add(start, offset) if position == index
        start += text.bytesize.to_u64
      end
      nil
    end

    def holds?(index : UInt64, position : UInt64, size : UInt64, quoted : String) : Bool
      text = @blocks.find { |block| block[0] == index }.try(&.[1]) || return false
      return false if position > text.bytesize.to_u64 || size > text.bytesize.to_u64 - position
      text.byte_slice(position.to_i, size.to_i) == quoted
    end

    def find(quoted : String, near : UInt64) : {UInt64, UInt64}?
      best = nil.as({UInt64, UInt64, UInt64}?)
      start = 0_u64
      @blocks.each do |index, text|
        cursor = 0
        while offset = text.byte_index(quoted, cursor)
          position = start + offset.to_u64
          distance = position >= near ? position - near : near - position
          best = {index, offset.to_u64, distance} if best.nil? || distance < best[2]
          cursor = offset + quoted.bytesize
        end
        start += text.bytesize.to_u64
      end
      best.try { |found| {found[0], found[1]} }
    end
  end
end
