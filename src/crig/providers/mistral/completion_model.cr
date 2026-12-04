module Crig::Providers::Mistral
  # The public model uses the dialect's existing prepared native Chat wire.
  struct CompletionModel
    include Crig::Completion::CompletionModel
    getter client : Client
    getter model : String

    def initialize(@client : Client, @model : String)
    end

    def self.make(client : Client, model : String) : self
      new(client, model)
    end

    def self.with_model(client : Client, model : String) : self
      new(client, model)
    end

    def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
    end

    def completion(request : Crig::Completion::Request::CompletionRequest)
      wire_model.call(request)
    end

    def stream(request : Crig::Completion::Request::CompletionRequest)
      wire_model.stream(request)
    end

    def into_agent_builder : Crig::AgentBuilder(self)
      Crig::AgentBuilder(self).new(self)
    end

    private def wire_model
      config = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MISTRAL, @client.api_key.token).with_base_url(@client.base_url)
      Crig::Driver::Model.new(config.chat(@model), Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))))
    end
  end
end
