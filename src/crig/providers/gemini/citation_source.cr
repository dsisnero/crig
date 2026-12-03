require "base64"

module Crig::Providers::Gemini
  struct CitationSource
    include JSON::Serializable

    @[JSON::Field(key: "uri")]
    getter uri : String?
    @[JSON::Field(key: "startIndex")]
    getter start_index : Int32?
    @[JSON::Field(key: "endIndex")]
    getter end_index : Int32?
    getter license : String?

    def initialize(@uri : String? = nil, @start_index : Int32? = nil, @end_index : Int32? = nil, @license : String? = nil)
    end
  end
end
