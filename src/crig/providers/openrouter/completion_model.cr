module Crig::Providers::OpenRouter
  # Native Chat on the gateway's own credential, headers and replay policy.
  struct CompletionModel
    include Crig::Completion::CompletionModel
    getter client : Client
    getter model : String
    getter? strict_tools : Bool
    getter? prompt_caching : Bool

    def initialize(@client : Client, @model : String, @strict_tools : Bool = false, @prompt_caching : Bool = false)
    end

    def self.make(client : Client, model : String) : self
      new(client, model)
    end

    def with_strict_tools : self
      self.class.new(@client, @model, true, @prompt_caching)
    end

    def with_prompt_caching : self
      self.class.new(@client, @model, @strict_tools, true)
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
      wire = @client.config.chat(@model).with_headers(@client.identity_headers)
      wire = wire.with_strict_tools if @strict_tools
      wire = wire.with_prompt_caching if @prompt_caching
      Crig::Driver::Model.new(wire, Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))))
    end
  end
end
