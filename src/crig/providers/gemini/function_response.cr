require "base64"

module Crig::Providers::Gemini
  struct FunctionResponse
    include JSON::Serializable

    getter name : String
    @[JSON::Field(emit_null: false)]
    getter id : String?
    getter response : JSON::Any?
    getter parts : Array(FunctionResponsePart)?

    def initialize(@name : String, @id : String? = nil, @response : JSON::Any? = nil, @parts : Array(FunctionResponsePart)? = nil)
    end
  end
end
