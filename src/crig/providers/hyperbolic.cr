module Crig
  module Providers
    module Hyperbolic
      HYPERBOLIC_API_BASE_URL = "https://api.hyperbolic.xyz"

      LLAMA_3_1_8B         = "meta-llama/Meta-Llama-3.1-8B-Instruct"
      LLAMA_3_3_70B        = "meta-llama/Llama-3.3-70B-Instruct"
      LLAMA_3_1_70B        = "meta-llama/Meta-Llama-3.1-70B-Instruct"
      LLAMA_3_70B          = "meta-llama/Meta-Llama-3-70B-Instruct"
      HERMES_3_70B         = "NousResearch/Hermes-3-Llama-3.1-70b"
      DEEPSEEK_2_5         = "deepseek-ai/DeepSeek-V2.5"
      QWEN_2_5_72B         = "Qwen/Qwen2.5-72B-Instruct"
      LLAMA_3_2_3B         = "meta-llama/Llama-3.2-3B-Instruct"
      QWEN_2_5_CODER_32B   = "Qwen/Qwen2.5-Coder-32B-Instruct"
      QWEN_QWQ_PREVIEW_32B = "Qwen/QwQ-32B-Preview"
      DEEPSEEK_R1_ZERO     = "deepseek-ai/DeepSeek-R1-Zero"
      DEEPSEEK_R1          = "deepseek-ai/DeepSeek-R1"
      SDXL1_0_BASE         = "SDXL1.0-base"
      SD2                  = "SD2"
      SD1_5                = "SD1.5"
      SSD                  = "SSD"
      SDXL_TURBO           = "SDXL-turbo"
      SDXL_CONTROLNET      = "SDXL-ControlNet"
      SD1_5_CONTROLNET     = "SD1.5-ControlNet"

      struct HyperbolicExt
      end

      struct HyperbolicBuilder
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = HYPERBOLIC_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          key = @api_key || raise "HYPERBOLIC_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      struct ApiErrorResponse
        include JSON::Serializable

        getter message : String

        def initialize(@message : String)
        end
      end

      struct ApiResponse(T)
        getter ok : T?
        getter error : ApiErrorResponse?

        def initialize(@ok : T? = nil, @error : ApiErrorResponse? = nil)
        end

        def self.from_json_value(value : JSON::Any, & : JSON::Any -> T) : self
          if message = value.as_h["message"]?.try(&.as_s?)
            new(error: ApiErrorResponse.new(message))
          else
            new(ok: yield value)
          end
        end
      end

      struct EmbeddingData
        include JSON::Serializable

        getter object : String
        getter embedding : Array(Float64)
        getter index : Int32

        def initialize(@object : String, @embedding : Array(Float64), @index : Int32)
        end
      end

      struct Usage
        include JSON::Serializable

        @[JSON::Field(key: "prompt_tokens")]
        getter prompt_tokens : Int32
        @[JSON::Field(key: "total_tokens")]
        getter total_tokens : Int32

        def initialize(@prompt_tokens : Int32, @total_tokens : Int32)
        end
      end

      struct Choice
        include JSON::Serializable

        getter index : Int32
        getter message : Crig::Providers::OpenAI::Chat::Message
        getter finish_reason : String

        def initialize(@index : Int32, @message : Crig::Providers::OpenAI::Chat::Message, @finish_reason : String)
        end

        def self.new(pull : JSON::PullParser)
          from_json_value(JSON.parse(pull.read_raw))
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            hash["index"].as_i,
            Crig::Providers::OpenAI::Chat::Message.from_json_value(hash["message"]),
            hash["finish_reason"].as_s,
          )
        end
      end

      struct CompletionResponse
        include JSON::Serializable

        getter id : String
        getter object : String
        getter created : Int64
        getter model : String
        getter choices : Array(Choice)
        getter usage : Usage?

        def initialize(
          @id : String,
          @object : String,
          @created : Int64,
          @model : String,
          @choices : Array(Choice),
          @usage : Usage? = nil,
        )
        end

        def to_completion_response : Crig::Completion::CompletionResponse(self)
          choice = @choices.first? || raise Crig::ProviderError.response("Response contained no choices")
          message = choice.message
          raise Crig::ProviderError.response("Response did not contain a valid message or tool call") unless message.kind.assistant?

          content = [] of Crig::Completion::AssistantContent
          message.assistant_content.each do |entry|
            text = case entry.kind
                   in .text?
                     entry.text
                   in .refusal?
                     entry.text
                   end
            content << Crig::Completion::AssistantContent.text(text) unless text.to_s.empty?
          end
          message.tool_calls.each do |call|
            content << Crig::Completion::AssistantContent.tool_call(
              call.id,
              call.function.name,
              call.function.arguments,
            )
          end
          raise Crig::ProviderError.response(Crig::Completion::EMPTY_RESPONSE_ERROR) if content.empty?

          usage = if response_usage = @usage
                    Crig::Completion::Usage.new(
                      input_tokens: response_usage.prompt_tokens.to_i64,
                      output_tokens: (response_usage.total_tokens - response_usage.prompt_tokens).to_i64,
                      total_tokens: response_usage.total_tokens.to_i64,
                      cached_input_tokens: 0_i64,
                    )
                  else
                    Crig::Completion::Usage.new
                  end

          Crig::Completion::CompletionResponse(self).new(
            Crig::OneOrMany(Crig::Completion::AssistantContent).many(content),
            usage,
            self,
            provider: "hyperbolic",
          )
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = HYPERBOLIC_API_BASE_URL)
        end

        def self.new(api_key : String, base_url : String = HYPERBOLIC_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = ENV["HYPERBOLIC_API_KEY"]? || raise "HYPERBOLIC_API_KEY not set"
          new(api_key, HYPERBOLIC_API_BASE_URL)
        end

        def self.from_val(input : Crig::BearerAuth) : self
          new(input.token, HYPERBOLIC_API_BASE_URL)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        def image_generation_model(model : String) : ImageGenerationModel
          ImageGenerationModel.new(self, model)
        end

        def audio_generation_model(model : String) : AudioGenerationModel
          AudioGenerationModel.new(self, model)
        end
      end

      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def self.with_model(client : Client, model : String) : self
          new(client, model)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # Both modes go through the v0.43 wire with Hyperbolic's dialect quirks
        # (upstream #2538): no tools or structured output, and the plain-text
        # history rewrite that strips tool-exchange remnants, so one decoder
        # folds both reply shapes and a stream carries the folded turn.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("hyperbolic", @model, request.preamble, nil)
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
            provider: "hyperbolic",
            model: @model,
            base_url: @client.base_url,
            quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.hyperbolic,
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

      struct Client
        include Crig::CompletionClient(Crig::Providers::Hyperbolic::CompletionModel)
      end
    end
  end
end

require "./hyperbolic/client_media"
