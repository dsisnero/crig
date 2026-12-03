module Crig::Providers::Gemini
  def self.resolve_request_model(default_model : String, completion_request : Crig::Completion::Request::CompletionRequest) : String
    completion_request.model || default_model
  end

  def self.completion_endpoint(model : String) : String
    "/v1beta/models/#{model}:generateContent"
  end

  def self.streaming_endpoint(model : String) : String
    "/v1beta/models/#{model}:streamGenerateContent"
  end
end
