require "base64"

module Crig::Providers::Gemini
  struct FunctionCall
    include JSON::Serializable

    getter name : String
    getter args : JSON::Any
    @[JSON::Field(emit_null: false)]
    getter id : String?

    def initialize(@name : String, @args : JSON::Any, @id : String? = nil)
    end
  end
end
