require "../wire/wire_citation"

module Crig::Completion
  struct Text
    def citations : Array(Citation)
      stored = @stored_citations
      if stored && stored.fingerprint == Fingerprint.of(@text)
        stored.list
      else
        [] of Citation
      end
    end

    def with_citations(citations : Enumerable(Citation)) : self
      copy = self
      copy.bind_citations(citations.select { |citation| fits_citation?(citation) }.to_a)
      copy
    end

    def clear_citations : Nil
      @stored_citations = nil
    end

    def cited(citation : Citation) : String?
      if span = citation.span
        return unless Span.checked(@text, span.start, span.end)
        @text.byte_slice(span.start.to_i, (span.end - span.start).to_i)
      else
        @text
      end
    end

    def span(range : Range) : Span?
      return if range.begin < 0 || range.end < 0
      finish = range.end.to_u64
      finish += 1 unless range.excludes_end?
      Span.checked(@text, range.begin.to_u64, finish)
    end

    # The indexed completion fold is the caller: invalid citations never fail a reply.
    def attach_citations(kept : Array(Citation), wire : Array(Crig::Wire::WireCitation)) : self
      list = kept.dup
      wire.each do |citation|
        span = citation.span.try(&.resolve(@text))
        if citation.span && span.nil?
          Log.warn { "dropped a citation whose span does not resolve or match its quote" }
          next
        end
        value = Citation.new(citation.sources)
        value.span = span
        list << value
      end
      copy = self
      copy.bind_citations(list)
      copy
    end

    protected def bind_citations(list : Array(Citation)) : Nil
      @stored_citations = list.empty? ? nil : Citations.new(Fingerprint.of(@text), list)
    end

    private def fits_citation?(citation : Citation) : Bool
      span = citation.span
      fits = span.nil? || !Span.checked(@text, span.start, span.end).nil?
      Log.warn { "dropped a citation whose span does not fit its text" } unless fits
      fits
    end

    protected def check_citations : Nil
      if stored = @stored_citations
        list = stored.list.select { |citation| fits_citation?(citation) }
        @stored_citations = list.empty? ? nil : Citations.new(stored.fingerprint, list)
      end
    end
  end
end
