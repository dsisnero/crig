module Crig
  # Opaque, cloneable access to a dynamically dispatched completion model.
  #
  # This is the runtime boundary for agents: it retains one live provider model
  # and exposes an optional diagnostic label used exclusively by model-routing
  # hooks. The model is not serialized or recreated per attempt.
  struct ModelHandle
    include Completion::CompletionModel

    getter inner : Completion::CompletionModelDyn
    getter label : String?

    def initialize(@inner : Completion::CompletionModelDyn, @label : String? = nil)
    end

    def self.new(model : M) : self forall M
      new(CompletionModelAdapter(M).new(model).as(Completion::CompletionModelDyn), nil)
    end

    def self.named(label : String, inner : Completion::CompletionModelDyn) : self
      new(inner, label)
    end

    # Erase a typed provider model at the agent boundary. Models that already
    # implement the dynamic interface use the more specific overload above.
    def self.named(label : String, model : M) : self forall M
      new(CompletionModelAdapter(M).new(model).as(Completion::CompletionModelDyn), label)
    end

    def self.make(_client, _model) : self
      raise "Cannot create a completion model handle from a client"
    end

    def completion(request : Completion::Request::CompletionRequest)
      @inner.completion(request)
    end

    def stream(request : Completion::Request::CompletionRequest)
      @inner.stream(request)
    end

    def completion_request(prompt : Completion::Message | String) : Completion::Request::CompletionRequestBuilder
      prompt_message = prompt.is_a?(String) ? Completion::Message.user(prompt) : prompt
      @inner.completion_request(prompt_message)
    end

    def composes_native_output_with_tools? : Bool
      @inner.composes_native_output_with_tools?
    end

    def rejects_forced_tool_choice? : Bool
      @inner.rejects_forced_tool_choice?
    end
  end
end
