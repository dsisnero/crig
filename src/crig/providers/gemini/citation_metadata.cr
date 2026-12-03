require "base64"

module Crig::Providers::Gemini
  struct CitationMetadata
    include JSON::Serializable

    @[JSON::Field(key: "citationSources")]
    getter citation_sources : Array(CitationSource) = [] of CitationSource

    def initialize(@citation_sources : Array(CitationSource) = [] of CitationSource)
    end
  end
end
