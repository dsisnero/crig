module Crig::Providers::Cohere
  # Public completion model; unary and streaming use the same routed native driver.
  struct CompletionModel
    include Crig::Completion::CompletionModel
    getter client : Client
    getter model : String
    getter wire : CohereChat

    def initialize(@client : Client, @model : String, wire : CohereChat? = nil)
      @wire = wire || @client.config.completion(@model)
    end

    def self.make(client : Client, model : String) : self
      new(client, model)
    end

    def with_route(route : ChatRoute) : self
      self.class.new(@client, @model, @wire.with_route(route))
    end

    def with_strict_tools : self
      self.class.new(@client, @model, @wire.with_strict_tools)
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

  struct Client
    include Crig::CompletionClient(Crig::Providers::Cohere::CompletionModel)
  end
end
