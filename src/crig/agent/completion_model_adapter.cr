module Crig
  # Adapts any typed completion model to the dynamic dispatch boundary used by
  # `ModelHandle`. The adapter retains the original model instance and forwards
  # every attempt; it never clones or recreates provider state.
  struct CompletionModelAdapter(M)
    include Completion::CompletionModelDyn

    def initialize(@inner : M)
    end

    def completion(request : Completion::Request::CompletionRequest)
      @inner.completion(request)
    end

    def stream(request : Completion::Request::CompletionRequest)
      @inner.stream(request)
    end

    def completion_request(prompt : Completion::Message) : Completion::Request::CompletionRequestBuilder
      @inner.completion_request(prompt)
    end

    def composes_native_output_with_tools? : Bool
      @inner.composes_native_output_with_tools?
    end

    def rejects_forced_tool_choice? : Bool
      @inner.rejects_forced_tool_choice?
    end
  end
end
