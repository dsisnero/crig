require "base64"

module Crig::Providers::Gemini
  struct CodeExecutionResult
    include JSON::Serializable

    getter outcome : CodeExecutionOutcome
    getter output : String?

    def initialize(@outcome : CodeExecutionOutcome, @output : String? = nil)
    end
  end
end
