require "base64"

module Crig::Providers::Gemini
  struct ExecutableCode
    include JSON::Serializable

    getter language : ExecutionLanguage
    getter code : String

    def initialize(@language : ExecutionLanguage, @code : String)
    end
  end
end
