module Crig::Providers::Ollama::Wire
  # Incrementally split a leading think block, holding only undecidable suffixes.
  class InlineThinking
    enum State
      Opening
      Inside
      Text
    end

    private OPEN  = "<think>"
    private CLOSE = "</think>"
    @state = State::Opening
    @held = ""
    @started = false
    @trim = false

    def content(content : String, writer : Writer) : Nil
      case @state
      in .text?
        text = @trim ? content.lstrip : content
        @trim = @trim && text.empty?
        writer.run(Crig::Operation::Block.text, text) unless text.empty?
      in .opening?
        @held += content
        trimmed = @held.lstrip
        if rest = trimmed.lchop?(OPEN)
          @held = ""
          @state = State::Inside
          self.content(rest, writer)
        elsif !OPEN.starts_with?(trimmed)
          text = @held
          @held = ""
          @state = State::Text
          writer.run(Crig::Operation::Block.text, text)
        end
      in .inside? then inside(content, writer)
      end
    end

    private def inside(content : String, writer : Writer) : Nil
      @held += content
      if index = @held.index(CLOSE)
        write_reasoning(@held[0, index].rstrip, writer)
        rest = @held[index + CLOSE.size..]
        @held = ""
        @state = State::Text
        @trim = true
        return self.content(rest, writer)
      end
      suffix = (1...CLOSE.size).to_a.reverse.find { |size| @held.ends_with?(CLOSE[0, size]) } || 0
      cut = @held[0, @held.size - suffix].rstrip.size
      write_reasoning(@held[0, cut], writer)
      @held = @held[cut..]
    end

    def release(writer : Writer) : Nil
      case @state
      in .opening? then writer.run(Crig::Operation::Block.text, @held) unless @held.empty?
      in .inside?  then write_reasoning(@held.rstrip, writer)
      in .text?
      end
      @held = ""
      @state = State::Text
      @trim = false
    end

    private def write_reasoning(text : String, writer : Writer) : Nil
      text = text.lstrip unless @started
      return if text.empty?
      self.class.reason(text, writer)
      @started = true
    end

    def self.reason(text : String, writer : Writer) : Nil
      index = writer.run(Crig::Operation::Block.reasoning, text)
      writer.edit(index) do |item|
        if fields = item.as_h?
          if thinking = fields["thinking"]?.try(&.as_s?)
            fields["thinking"] = JSON::Any.new(thinking + text)
          end
          item
        else
          JSON::Any.new({"thinking" => JSON::Any.new(text)})
        end
      end
    end
  end
end
