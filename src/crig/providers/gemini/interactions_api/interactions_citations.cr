module Crig::Providers::Gemini::Interactions
  # Text entry offsets count UTF-8 bytes, including omitted zero starts.
  module InteractionsCitations
    alias C = Crig::Completion
    alias N = Gemini::Wire::GenerateContentFields

    def self.of(entry : JSON::Any) : Crig::Wire::WireCitation?
      kind = N.str(entry, "type")
      location = location(entry, kind) || return
      title_key = kind == "url_citation" ? "title" : kind == "file_citation" ? "file_name" : "name"
      source = C::Source.new(location)
      if title = N.str(entry, title_key)
        source = source.title(title)
      end
      span = N.offset(entry, "end_index").try { |stop| Crig::Wire::WireSpan.new(N.offset(entry, "start_index") || 0_u64, stop, Crig::Wire::SpanUnit::Bytes) }
      Crig::Wire::WireCitation.new(span, [source])
    end

    private def self.location(item : JSON::Any, kind : String?) : C::SourceLocation?
      case kind
      when "url_citation"
        N.str(item, "url").try { |url| C::SourceLocation.url(url) }
      when "file_citation"
        page = N.offset(item, "page_number")
        within = page && page <= UInt32::MAX ? C::DocumentRange.pages(page.to_u32...{page + 1, UInt32::MAX.to_u64}.min.to_u32) : nil
        C::SourceLocation.document(id: N.str(item, "document_uri"), within: within)
      when "place_citation"
        if url = N.str(item, "url")
          C::SourceLocation.url(url)
        elsif id = N.str(item, "place_id")
          C::SourceLocation.document(id: id)
        end
      end
    end
  end
end
