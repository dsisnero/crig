module Crig::Providers::Cohere::Wire
  # Citation projection; the unchanged native citation also stays on its item.
  module ChatCitations
    def self.of(citation : JSON::Any) : Crig::Wire::WireCitation?
      start = Crig::JSONUtils::Lenient.u64(citation, "start") || return
      stop = Crig::JSONUtils::Lenient.u64(citation, "end") || return
      span = Crig::Wire::WireSpan.new(start, stop, Crig::Wire::SpanUnit::Chars)
      if text = Crig::JSONUtils::Lenient.str(citation, "text")
        span = span.quoted(text)
      end
      sources = Crig::JSONUtils::Lenient.arr(citation, "sources").compact_map do |source|
        id = Crig::JSONUtils::Lenient.str(source, "id") || next
        case Crig::JSONUtils::Lenient.str(source, "type")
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
