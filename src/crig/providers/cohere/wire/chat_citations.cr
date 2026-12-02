module Crig::Providers::Cohere::Wire
  # Citation projection; the unchanged native citation also stays on its item.
  module ChatCitations
    def self.of(citation : JSON::Any) : Crig::Wire::WireCitation?
      start = ChatFields.offset(citation, "start") || return
      stop = ChatFields.offset(citation, "end") || return
      span = Crig::Wire::WireSpan.new(start, stop, Crig::Wire::SpanUnit::Chars)
      if text = ChatFields.str(citation, "text")
        span = span.quoted(text)
      end
      sources = ChatFields.array(citation, "sources").compact_map do |source|
        id = ChatFields.str(source, "id") || next
        case ChatFields.str(source, "type")
        when "document"
          value = Crig::Completion::Source.new(Crig::Completion::SourceLocation.document(id: id))
          title = source.dig?("document", "title").try(&.as_s?)
          title ? value.title(title) : value
        when "tool"
          Crig::Completion::Source.new(Crig::Completion::SourceLocation.tool_output(id))
        end
      end
      Crig::Wire::WireCitation.new(span, sources)
    end
  end
end
