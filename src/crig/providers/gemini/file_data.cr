require "base64"

module Crig::Providers::Gemini
  struct FileData
    include JSON::Serializable

    @[JSON::Field(key: "mimeType")]
    getter mime_type : String?
    @[JSON::Field(key: "fileUri")]
    getter file_uri : String

    def initialize(@file_uri : String, @mime_type : String? = nil)
    end
  end
end
