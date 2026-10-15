module Crig
  module HttpClient
    # Incremental SSE and newline-delimited framing of response bytes
    # (upstream #2538). The transport layer owns byte splitting and yields
    # `WireFrame`s; a decoder never splits bytes.
    #
    # SSE dispatch requires a blank line; incomplete events are not flushed at
    # EOF. NDJSON permits a final unterminated line through `NdjsonFramer#finish`.

    # How a reply's bytes are split into wire frames.
    enum Framing
      # `text/event-stream`: the WHATWG event-stream grammar (`SseFramer`).
      Sse
      # Newline-delimited JSON (`NdjsonFramer`).
      Ndjson
      # The whole body is one frame.
      Whole

      # Split a whole reply body into the frames a decoder reads: one per SSE
      # event with a non-blank `data` field, one per NDJSON line, or the whole
      # body.
      def split(bytes : Bytes) : Array(WireFrame)
        case self
        in .sse?
          SseFramer.new.push(bytes)
            .reject(&.data.strip.empty?)
            .map { |event| WireFrame.text(event.data) }
        in .ndjson?
          framer = NdjsonFramer.new
          lines = framer.push(bytes)
          if last = framer.finish
            lines << last
          end
          lines.map { |line| WireFrame.from_bytes(line) }
        in .whole?
          bytes.empty? ? ([] of WireFrame) : [WireFrame.from_bytes(bytes)]
        end
      end
    end

    # One transport frame, after framing but before decoding.
    struct WireFrame
      enum Kind
        Text
        Bytes
      end

      getter kind : Kind
      getter text : String?
      getter bytes : Bytes?

      def initialize(@kind : Kind, @text : String? = nil, @bytes : Bytes? = nil)
      end

      def self.text(text : String) : self
        new(Kind::Text, text: text)
      end

      def self.bytes(bytes : Bytes) : self
        new(Kind::Bytes, bytes: bytes)
      end

      # A frame of `bytes`: text when they are valid UTF-8.
      def self.from_bytes(bytes : Bytes) : self
        if text = utf8(bytes)
          new(Kind::Text, text: text)
        else
          new(Kind::Bytes, bytes: bytes)
        end
      end

      private def self.utf8(bytes : Bytes) : String?
        text = String.new(bytes)
        text.valid_encoding? ? text : nil
      end

      # The frame payload as text (lossy for byte frames).
      def as_str : String
        case @kind
        in .text?  then @text || ""
        in .bytes? then String.new(@bytes || Bytes.empty).scrub
        end
      end
    end

    # One dispatched `text/event-stream` event.
    struct SseEvent
      # The `event:` field, `"message"` when the stream named none.
      getter event : String
      # The joined `data:` fields, without the terminating newline.
      getter data : String
      # The stream's last event id, empty when none was ever set.
      getter id : String
      # Most recent parsed `retry:` value since the previous emitted event.
      getter retry : Int64?

      def initialize(@event : String = "message", @data : String = "", @id : String = "", @retry : Int64? = nil)
      end
    end

    # A push parser for the WHATWG `text/event-stream` grammar.
    class SseFramer
      BOM = Bytes[0xef, 0xbb, 0xbf]

      @buffer = Bytes.empty
      @event_type = ""
      @data = ""
      @last_event_id = ""
      @retry : Int64? = nil
      @bom_prefix = 0
      @bom_done = false
      @since_dispatch = 0

      # Feed one transport chunk; yields every event it completed.
      def push(chunk : Bytes) : Array(SseEvent)
        chunk = strip_bom(chunk)
        @buffer += chunk
        ready = [] of SseEvent
        while pair = terminated_line(@buffer)
          line_len, consumed = pair
          text = String.new(@buffer[0, line_len]).scrub
          @buffer = @buffer[consumed..]
          @since_dispatch &+= consumed
          if event = consume_line(text)
            ready << event
          end
        end
        ready
      end

      # Count of buffered bytes and complete lines since the last blank line.
      # Excludes any undecided leading BOM prefix; exposes no frame data.
      def pending : Int32
        @since_dispatch + @buffer.size
      end

      # Consume the stream's optional leading BOM, which may itself be split
      # across chunks. Returns the chunk with any BOM bytes removed.
      private def strip_bom(chunk : Bytes) : Bytes
        return chunk if @bom_done

        offset = 0
        while offset < chunk.size
          byte = chunk[offset]
          if BOM[@bom_prefix]? != byte
            matched = @bom_prefix
            @bom_prefix = 0
            @bom_done = true
            @buffer += BOM[0, matched]
            return chunk[offset..]
          end
          @bom_prefix += 1
          offset += 1
          if @bom_prefix == BOM.size
            @bom_prefix = 0
            @bom_done = true
            return chunk[offset..]
          end
        end
        chunk[offset..]
      end

      # Process one complete line of the grammar; a blank line dispatches.
      private def consume_line(line : String) : SseEvent?
        return dispatch if line.empty?
        return if line.starts_with?(':')

        field, value =
          if index = line.index(':')
            rest = line[(index + 1)..]
            {line[0, index], rest.starts_with?(' ') ? rest[1..] : rest}
          else
            {line, ""}
          end
        case field
        when "event"
          @event_type = value
        when "data"
          @data += value
          @data += '\n'
        when "id"
          @last_event_id = value unless value.includes?('\0')
        when "retry"
          if !value.empty? && value.each_char.all?(&.ascii_number?)
            @retry = value.to_i64?
          end
        end
        nil
      end

      # A blank line ends an event. An event with no data is not dispatched: it
      # only resets the event type, as the grammar says.
      private def dispatch : SseEvent?
        @since_dispatch = 0
        if @data.empty?
          @event_type = ""
          return
        end
        @data = @data[0, @data.size - 1]
        event =
          if @event_type.empty?
            "message"
          else
            current = @event_type
            @event_type = ""
            current
          end
        result = SseEvent.new(event: event, data: @data, id: @last_event_id, retry: @retry)
        @retry = nil
        @data = ""
        @event_type = ""
        result
      end

      # The first complete line in `buffer` as `{line length, bytes consumed}`.
      # A trailing lone CR is deferred until another byte arrives so a split
      # CRLF is consumed as one terminator.
      private def terminated_line(buffer : Bytes) : {Int32, Int32}?
        pos = buffer.index { |byte| byte == 0x0a_u8 || byte == 0x0d_u8 }
        return if pos.nil?

        case buffer[pos]
        when 0x0a_u8
          {pos, pos + 1}
        when 0x0d_u8
          return if pos + 1 >= buffer.size

          buffer[pos + 1] == 0x0a_u8 ? {pos, pos + 2} : {pos, pos + 1}
        end
      end
    end

    # Splits nonempty newline-delimited payloads without validating JSON. A
    # nonempty unterminated last line is available through `finish`.
    class NdjsonFramer
      @buffer = Bytes.empty

      # Feed one transport chunk; yields every line it completed. Blank lines
      # are not frames.
      def push(chunk : Bytes) : Array(Bytes)
        @buffer += chunk
        ready = [] of Bytes
        while pos = @buffer.index(0x0a_u8)
          line = @buffer[0, pos]
          @buffer = @buffer[pos + 1..]
          line = line[0, line.size - 1] if line.last? == 0x0d_u8
          ready << line unless line.empty?
        end
        ready
      end

      # The unterminated last line, if the stream ended with one.
      def finish : Bytes?
        line = @buffer
        @buffer = Bytes.empty
        line.empty? ? nil : line
      end

      # Bytes of an unterminated trailing line, for truncation diagnostics.
      def pending : Int32
        @buffer.size
      end
    end
  end
end
