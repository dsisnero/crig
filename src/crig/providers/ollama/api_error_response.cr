module Crig::Providers::Ollama
  struct ApiErrorResponse
    include JSON::Serializable

    getter message : String

    def initialize(@message : String)
    end
  end
end
