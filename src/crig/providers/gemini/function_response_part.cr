require "base64"

module Crig::Providers::Gemini
  struct FunctionResponsePart
    include JSON::Serializable

    @[JSON::Field(key: "inlineData")]
    getter inline_data : FunctionResponseInlineData?
    @[JSON::Field(key: "fileData")]
    getter file_data : FileData?

    def initialize(@inline_data : FunctionResponseInlineData? = nil, @file_data : FileData? = nil)
    end
  end
end
