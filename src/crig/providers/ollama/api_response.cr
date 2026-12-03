module Crig::Providers::Ollama
  struct ApiResponse(T)
    getter ok : T?
    getter error : ApiErrorResponse?

    def initialize(@ok : T? = nil, @error : ApiErrorResponse? = nil)
    end

    def self.from_json_value(value : JSON::Any, & : JSON::Any -> T) : self
      if message = value.as_h["message"]?.try(&.as_s?)
        new(error: ApiErrorResponse.new(message))
      else
        new(ok: yield value)
      end
    end
  end
end
