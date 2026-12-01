require "./messages_fields"

module Crig::Providers::Anthropic::Wire
  # Anthropic cites whole text blocks; document offsets retain their own unit.
  module MessagesCitations
    alias C = Crig::Completion
    alias N = MessagesFields

    def self.of(citation : JSON::Any) : Crig::Wire::WireCitation?
      location = location(citation) || return
      source = C::Source.new(location)
      if title = N.str(citation, "document_title") || N.str(citation, "title")
        source = source.title(title)
      end
      if cited = N.str(citation, "cited_text")
        source = source.cited_text(cited)
      end
      Crig::Wire::WireCitation.new(nil, [source])
    end

    private def self.number(item : JSON::Any, key : String) : UInt32?
      N.number(item, key).try { |count| count <= UInt32::MAX ? count.to_u32 : nil }
    end

    private def self.range(item : JSON::Any, first : String, last : String) : Range(UInt32, UInt32)?
      start = number(item, first)
      finish = number(item, last)
      start && finish ? (start...finish) : nil
    end

    private def self.within(item : JSON::Any, kind : String) : C::DocumentRange?
      case kind
      when "char_location"
        start = N.number(item, "start_char_index")
        finish = N.number(item, "end_char_index")
        C::DocumentRange.chars(start...finish) if start && finish
      when "page_location"
        range(item, "start_page_number", "end_page_number").try { |bounds| C::DocumentRange.pages(bounds) }
      when "content_block_location"
        range(item, "start_block_index", "end_block_index").try { |bounds| C::DocumentRange.blocks(bounds) }
      end
    end

    private def self.location(item : JSON::Any) : C::SourceLocation?
      case kind = N.str(item, "type")
      when "char_location", "page_location", "content_block_location"
        C::SourceLocation.document(number(item, "document_index"), N.str(item, "file_id"), within(item, kind || ""))
      when "search_result_location"
        index = number(item, "search_result_index")
        source = N.str(item, "source")
        C::SourceLocation.search_result(index, source, range(item, "start_block_index", "end_block_index")) if index && source
      when "web_search_result_location"
        N.str(item, "url").try { |url| C::SourceLocation.url(url) }
      end
    end
  end
end
