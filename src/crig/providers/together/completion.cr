module Crig
  module Providers
    module Together
      # Together AI's completion model identifiers (upstream
      # `providers/together/completion.rs`, v0.44): the eight ids the pin kept
      # when the provider moved onto the OpenAI-compatible wire (#2656). The
      # catalog lists them; the model-listing table has more entries than these
      # public constants.
      LLAMA_3_8B_CHAT_HF           = "meta-llama/Llama-3-8b-chat-hf"
      LLAMA_3_8B_INSTRUCT          = "meta-llama/Meta-Llama-3-8B-Instruct"
      LLAMA_3_70B_INSTRUCT         = "meta-llama/Meta-Llama-3-70B-Instruct"
      LLAMA_2_70B_CHAT_TOGETHER    = "togethercomputer/llama-2-70b-chat"
      MIXTRAL_8X7B_INSTRUCT_V0_1   = "mistralai/Mixtral-8x7B-Instruct-v0.1"
      LLAMA_3_1_8B_INSTRUCT_TURBO  = "meta-llama/Meta-Llama-3.1-8B-Instruct-Turbo"
      LLAMA_3_1_70B_INSTRUCT_TURBO = "meta-llama/Meta-Llama-3.1-70B-Instruct-Turbo"
      QWEN2_5_72B_INSTRUCT_TURBO   = "Qwen/Qwen2.5-72B-Instruct-Turbo"

      # Together's public completion model: the dialect's chat wire on the
      # client's transport. The dialect carries the provider's request rules —
      # structured output is per model, the chat path carries its own `/v1`, and
      # only one specific tool can be forced (upstream #2538).
      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # Both modes go through the shared OpenAI-compatible wire with Together's
        # dialect quirks. One decoder folds both reply shapes, so a stream
        # carries the folded terminal record.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("together", @model, request.preamble, nil)
          response = @client.chat(@model).call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          @client.chat(@model).stream(request)
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Together::CompletionModel)
      end
    end
  end
end
