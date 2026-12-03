module Crig::Providers::Ollama
  # Shared public completion adapter for either Ollama protocol.
  struct ChatModel(W)
    include Crig::Completion::CompletionModel
    getter client : Client
    getter model : String
    getter wire : W

    def initialize(@client : Client, @model : String, @wire : W)
    end

    def self.make(client : Client, model : String) : self
      new(client, model, client.config.completion(model))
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

    private def wire_model
      Crig::Driver::Model.new(@wire, Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))))
    end
  end

  alias CompletionModel = ChatModel(Crig::Providers::OpenAI::Wire::Chat::ChatWire)

  struct Client
    include Crig::CompletionClient(CompletionModel)
    include Crig::EmbeddingsClient(EmbeddingModel)
  end
end
