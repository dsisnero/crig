module Crig::Providers::Anthropic
  # Public model over the same prepared native Messages wire as configured calls.
  struct CompletionModel
    include Crig::Completion::CompletionModel
    getter client : Client
    getter model : String
    getter wire : Wire::Messages

    def initialize(@client : Client, @model : String, wire : Wire::Messages? = nil)
      @wire = wire || @client.config.completion(@model)
    end

    def self.make(client : Client, model : String) : self
      new(client, model)
    end

    def default_max_tokens : Int64?
      @wire.default_max_tokens.try(&.to_i64)
    end

    def prompt_caching? : Bool
      @wire.prompt_caching?
    end

    def strict_tools? : Bool
      @wire.strict_tools?
    end

    def with_default_max_tokens(tokens : Int32) : self
      self.class.new(@client, @model, @wire.with_default_max_tokens(tokens))
    end

    def with_prompt_caching : self
      self.class.new(@client, @model, @wire.with_prompt_caching)
    end

    def with_strict_tools : self
      self.class.new(@client, @model, @wire.with_strict_tools)
    end

    def with_static_prefix_cache_ttl(ttl : CacheTtl) : self
      self.class.new(@client, @model, @wire.with_static_prefix_cache_ttl(ttl))
    end

    def with_tool_input_streaming(value : Wire::ToolInputStreaming) : self
      self.class.new(@client, @model, @wire.with_tool_input_streaming(value))
    end

    def composes_native_output_with_tools? : Bool
      true
    end

    def rejects_forced_tool_choice? : Bool
      Anthropic.rejects_forced_tool_choice?(@model)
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
      Crig::Driver::Model.new(@wire, @client.messages_transport)
    end
  end

  struct Client
    include Crig::CompletionClient(CompletionModel)

    def completion_model(model : String) : CompletionModel
      CompletionModel.new(self, model)
    end
  end
end
