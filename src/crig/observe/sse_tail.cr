module Crig
  module Observe
    # Bounded SSE tail-byte counting for observability without retaining frame
    # data (upstream #2502). Counts bytes after the most recent SSE event
    # delimiter, across body chunks. The optional leading UTF-8 BOM is ignored;
    # no other data is retained.
    class SseTail
      BOM = Bytes[0xef, 0xbb, 0xbf]

      @pending = 0_i64
      @line_has_bytes = false
      @after_cr = false
      @bom_prefix = 0
      @prefix_done = false

      def feed(bytes : Bytes) : Nil
        bytes.each do |byte|
          unless @prefix_done
            if BOM[@bom_prefix]? == byte
              @bom_prefix += 1
              if @bom_prefix == BOM.size
                @prefix_done = true
                @bom_prefix = 0
              end
              next
            end
            @prefix_done = true
            (0...@bom_prefix).each { |index| consume(BOM[index]) }
            @bom_prefix = 0
          end
          consume(byte)
        end
      end

      # Raw byte count since the last blank line (saturated at Int64::MAX).
      def pending : Int64
        @pending + @bom_prefix
      end

      private def consume(byte : UInt8) : Nil
        if @after_cr && byte == 0x0a_u8
          @after_cr = false
          # The LF belongs to the preceding CR, including when that CR finished
          # a blank delimiter line at the end of another chunk.
          @pending += 1 unless @pending == 0
          return
        end
        @after_cr = false
        @pending += 1
        if byte == 0x0d_u8 || byte == 0x0a_u8
          @pending = 0_i64 unless @line_has_bytes
          @line_has_bytes = false
          @after_cr = byte == 0x0d_u8
        else
          @line_has_bytes = true
        end
      end
    end
  end
end
