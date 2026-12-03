require "base64"

module Crig::Providers::Gemini
  struct Blob
    include JSON::Serializable

    @[JSON::Field(key: "mimeType")]
    getter mime_type : String
    getter data : String

    def initialize(@mime_type : String, @data : String)
    end
  end
end
