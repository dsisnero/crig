module Crig
  module Providers
    module HuggingFace
      GEMMA_2              = "google/gemma-2-2b-it"
      META_LLAMA_3_1       = "meta-llama/Meta-Llama-3.1-8B-Instruct"
      SMALLTHINKER_PREVIEW = "PowerInfer/SmallThinker-3B-Preview"
      QWEN2_5              = "Qwen/Qwen2.5-7B-Instruct"
      QWEN2_5_CODER        = "Qwen/Qwen2.5-Coder-32B-Instruct"
      QWEN2_VL             = "Qwen/Qwen2-VL-7B-Instruct"
      QWEN_QVQ_PREVIEW     = "Qwen/QVQ-72B-Preview"

      # Transcription model identifiers (upstream `huggingface.rs`).
      WHISPER_LARGE_V3       = "openai/whisper-large-v3"
      WHISPER_LARGE_V3_TURBO = "openai/whisper-large-v3-turbo"
      WHISPER_SMALL          = "openai/whisper-small"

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

        # Both modes go through the v0.43 wire with the router's dialect quirks
        # (upstream #2538): upstream spells the provider
        # `openai_vendor!(openai::wire::HUGGINGFACE, "Hugging Face")`, whose
        # `Dialect::gateway` is the bare host `https://router.huggingface.co`
        # with `completion_path: "/v1/chat/completions"`, structured output off
        # (it is per model behind the router) and
        # `BodyRewrite::HuggingFaceRouter`, which qualifies the resolved model
        # for the backend the client's sub-provider names. The sub-provider is
        # the wire's `SubRoute`, so the provider never pre-qualifies a model
        # itself, and a per-request override is qualified exactly once. One
        # decoder folds both reply shapes, so a stream carries the folded
        # terminal record.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("huggingface", @model, request.preamble, nil)
          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        # The wire this model drives: the router's dialect on the client's base
        # URL, carrying the backend the router forwards to. The modality
        # endpoints (transcription, image generation) stay outside it — they
        # address the model as their own path.
        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
            provider: "huggingface",
            model: @model,
            base_url: @client.base_url,
            quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.huggingface,
            headers: {"Authorization" => "Bearer #{@client.api_key.token}"},
            sub_route: @client.subprovider,
          )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end
      end
    end
  end
end
