require "./responses_native"

module Crig::Providers::OpenAI
  module ResponsesNative
    # The offset unit is undocumented: retain it in native annotations and cite
    # the whole block, in content/annotation order (streaming.rs::citations_of).
    def self.citations(item : JSON::Any) : Array(Crig::Wire::WireCitation)
      array(item, "content").flat_map do |part|
        array(part, "annotations").compact_map do |entry|
          source = citation_source(entry)
          Crig::Wire::WireCitation.new(nil, [source]) if source
        end
      end
    end

    private def self.citation_source(entry : JSON::Any) : C::Source?
      location = case str(entry, "type")
                 when "url_citation"
                   url = str(entry, "url").presence
                   return unless url
                   C::SourceLocation.url(url)
                 when "file_citation", "file_path", "container_file_citation"
                   file_id = str(entry, "file_id").presence
                   return unless file_id
                   C::SourceLocation.file(file_id, str(entry, "filename").presence, str(entry, "container_id").presence)
                 else
                   return
                 end
      source = C::Source.new(location)
      title = str(entry, "title").presence
      title ? source.title(title) : source
    end
  end
end
