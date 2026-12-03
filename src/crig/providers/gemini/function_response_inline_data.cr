require "base64"

module Crig::Providers::Gemini
  struct FunctionResponseInlineData
    include JSON::Serializable

    @[JSON::Field(key: "mimeType")]
    getter mime_type : String
    getter data : String
    @[JSON::Field(key: "displayName")]
    getter display_name : String?

    def initialize(@mime_type : String, @data : String, @display_name : String? = nil)
    end
  end
end
