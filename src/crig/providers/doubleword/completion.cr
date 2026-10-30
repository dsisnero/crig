module Crig
  module Providers
    module Doubleword
      QWEN3_5_4B        = "Qwen/Qwen3.5-4B"
      QWEN3_5_9B        = "Qwen/Qwen3.5-9B"
      QWEN3_5_397B_A17B = "Qwen/Qwen3.5-397B-A17B-FP8"
      QWEN3_6_35B_A3B   = "Qwen/Qwen3.6-35B-A3B-FP8"
      GPT_OSS_20B       = "openai/gpt-oss-20b"
      GPT_OSS_120B      = "openai/gpt-oss-120b"
      DEEPSEEK_V4_PRO   = "deepseek-ai/DeepSeek-V4-Pro"
      DEEPSEEK_V4_FLASH = "deepseek-ai/DeepSeek-V4-Flash"
      KIMI_K2_6         = "moonshotai/Kimi-K2.6"
      GLM_5_2           = "zai-org/GLM-5.2-FP8"
      QWEN3_VL_30B      = "Qwen/Qwen3-VL-30B-A3B-Instruct-FP8"
      QWEN3_VL_235B     = "Qwen/Qwen3-VL-235B-A22B-Instruct-FP8"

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

        # Both modes go through the v0.43 wire with Doubleword's dialect quirks
        # (upstream #2538): the provider is upstream's `openai_vendor!` on the
        # `DOUBLEWORD` dialect, whose only deviation from the baseline is the
        # untrustworthy reasoning count. One decoder folds both reply shapes, so
        # a stream carries the folded turn and a unary reply keeps the terminal
        # record the legacy conversion dropped.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("doubleword", @model, request.preamble, nil)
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

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
            provider: "doubleword",
            model: @model,
            base_url: @client.base_url,
            quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.doubleword,
            headers: {"Authorization" => "Bearer #{@client.api_key.token}"},
          )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end
    end
  end
end
