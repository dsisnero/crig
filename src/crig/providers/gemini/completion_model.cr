require "base64"

module Crig::Providers::Gemini
  struct CompletionModel
    include Crig::Completion::CompletionModel

    getter client : Client
    getter model : String
    getter wire : Wire::GenerateContent

    def initialize(@client : Client, @model : String, wire : Wire::GenerateContent? = nil)
      @wire = wire || @client.config.completion(@model)
    end

    def self.make(client : Client, model : String) : self
      new(client, model)
    end

    def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
    end

    def with_cached_content(name : String) : self
      self.class.new(@client, @model, @wire.with_cached_content(name))
    end

    def with_thought_replay(replay : ThoughtReplay) : self
      self.class.new(@client, @model, @wire.with_thought_replay(replay))
    end

    def caching(book : Caching::CacheBook)
      wire_model.caching(book)
    end

    # One unary reply, through the GenerateContent wire (upstream
    # `Model<GenerateContent, T>`): the wire builds the body, addresses the
    # endpoint and decodes the reply, and the driver folds it.
    def completion(request : Crig::Completion::Request::CompletionRequest)
      wire_model.call(request)
    end

    # One streamed reply, through the same wire and the same decoder, so a
    # turn's unary and streamed shapes normalize identically.
    def stream(request : Crig::Completion::Request::CompletionRequest)
      wire_model.stream(request)
    end

    # The wire bound to a transport rooted at this client's API root.
    private def wire_model
      Crig::Driver::Model.new(
        @wire,
        Crig::Driver::HttpTransport.new(
          Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
        ),
      )
    end
  end
end
