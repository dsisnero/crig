module Crig
  module Client
    struct FinalCompletionResponse
      include JSON::Serializable
      include Crig::Completion::GetTokenUsage

      getter usage : Crig::Completion::Usage?
      getter provider_request_id : String?

      def initialize(@usage : Crig::Completion::Usage? = nil, @provider_request_id : String? = nil)
      end

      def token_usage : Crig::Completion::Usage?
        @usage
      end
    end

    # Shared client mixin for completion-capable providers.
    # This is the ergonomic entry point used throughout the repo:
    # choose a model, then branch into an agent or extractor builder.
    module CompletionClient(M)
      abstract def completion_model(model : String) : M

      # Build an agent directly from a provider client and model identifier.
      def agent(model : String) : Crig::AgentBuilder(M)
        Crig::AgentBuilder(M).new(completion_model(model))
      end

      # Build a structured extractor directly from a provider client and model identifier.
      def extractor(type : T.class, model : String) : Crig::ExtractorBuilder(M, T) forall T
        Crig::ExtractorBuilder(M, T).new(completion_model(model))
      end
    end

    # Dynamic completion client surface used by the dyn-client builder.
    module CompletionClientDyn
      abstract def completion_model(model : String) : Crig::Completion::CompletionModelDyn

      # Dynamic clients still expose the same builder-first agent entry point.
      def agent(model : String) : Crig::AgentBuilder(Crig::ModelHandle)
        Crig::AgentBuilder(Crig::ModelHandle).new(
          Crig::ModelHandle.new(completion_model(model))
        )
      end
    end

    alias CompletionModelHandle = Crig::ModelHandle
  end
end
