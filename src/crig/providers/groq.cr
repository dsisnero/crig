require "http/client"
require "http/formdata"

module Crig
  module Providers
    module Groq
      GROQ_API_BASE_URL = "https://api.groq.com/openai/v1"

      # Model ids follow https://console.groq.com/docs/models; retired ids are
      # listed at https://console.groq.com/docs/deprecations (upstream #2424).
      # `llama-3.1-8b-instant` and `llama-3.3-70b-versatile` left the free and
      # developer tiers on 2026-08-16 but are still served to enterprise
      # contracts.
      LLAMA_3_1_8B_INSTANT    = "llama-3.1-8b-instant"
      LLAMA_3_3_70B_VERSATILE = "llama-3.3-70b-versatile"
      GPT_OSS_120B            = "openai/gpt-oss-120b"
      GPT_OSS_20B             = "openai/gpt-oss-20b"
      GPT_OSS_SAFEGUARD_20B   = "openai/gpt-oss-safeguard-20b"
      QWEN3_8_27B             = "qwen/qwen3.8-27b"
      MINIMAX_M2_7            = "minimaxai/minimax-m2.7"
      WHISPER_LARGE_V3        = "whisper-large-v3"
      WHISPER_LARGE_V3_TURBO  = "whisper-large-v3-turbo"

      struct GroqExt
      end

      struct GroqBuilder
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String

        def initialize(@api_key : String? = nil, @base_url : String = GROQ_API_BASE_URL)
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        def build : Client
          key = @api_key || raise "GROQ_API_KEY not set"
          Client.new(key, @base_url)
        end
      end

      struct ApiErrorResponse
        include JSON::Serializable

        getter message : String

        def initialize(@message : String)
        end
      end

      enum ReasoningFormat
        Parsed
        Raw
        Hidden

        def to_json(json : JSON::Builder) : Nil
          json.string(to_s.downcase)
        end
      end

      struct GroqAdditionalParameters
        getter reasoning_format : ReasoningFormat?
        getter include_reasoning : Bool?
        getter extra : Hash(String, JSON::Any)?

        def initialize(
          @reasoning_format : ReasoningFormat? = nil,
          @include_reasoning : Bool? = nil,
          @extra : Hash(String, JSON::Any)? = nil,
        )
        end

        def self.from_json_value(value : JSON::Any) : self
          object = value.as_h
          extra = object.dup
          reasoning_format = case raw = extra.delete("reasoning_format").try(&.as_s?)
                             when "parsed" then ReasoningFormat::Parsed
                             when "raw"    then ReasoningFormat::Raw
                             when "hidden" then ReasoningFormat::Hidden
                             when nil      then nil
                             else
                               # The caller's own `additional_params` named a
                               # reasoning format this adapter cannot send, so
                               # the request is refused (upstream
                               # `ProviderError::Request`).
                               raise Crig::ProviderError.request("Unsupported Groq reasoning format: #{raw}")
                             end
          include_reasoning = extra.delete("include_reasoning").try(&.as_bool?)
          new(reasoning_format, include_reasoning, extra.empty? ? nil : extra)
        end

        def write_fields(json : JSON::Builder) : Nil
          json.field "reasoning_format", @reasoning_format unless @reasoning_format.nil?
          json.field "include_reasoning", @include_reasoning unless @include_reasoning.nil?
          if extra = @extra
            extra.each do |key, value|
              json.field key, value
            end
          end
        end
      end

      struct StreamOptions
        getter? include_usage : Bool

        def initialize(@include_usage : Bool = false)
        end

        def include_usage : Bool
          @include_usage
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "include_usage", @include_usage
          end
        end
      end

      struct GroqCompletionRequest
        getter model : String
        getter messages : Array(Crig::Providers::OpenAI::Chat::Message)
        getter temperature : Float64?
        getter tools : Array(Crig::Providers::OpenAI::Chat::ToolDefinition)
        getter tool_choice : Crig::Providers::OpenAI::Chat::ToolChoice?
        getter additional_params : GroqAdditionalParameters?
        getter? stream : Bool
        getter stream_options : StreamOptions?

        def initialize(
          @model : String,
          @messages : Array(Crig::Providers::OpenAI::Chat::Message),
          @temperature : Float64? = nil,
          @tools : Array(Crig::Providers::OpenAI::Chat::ToolDefinition) = [] of Crig::Providers::OpenAI::Chat::ToolDefinition,
          @tool_choice : Crig::Providers::OpenAI::Chat::ToolChoice? = nil,
          @additional_params : GroqAdditionalParameters? = nil,
          @stream : Bool = false,
          @stream_options : StreamOptions? = nil,
        )
        end

        def stream : Bool
          @stream
        end

        def self.from_request(default_model : String, req : Crig::Completion::Request::CompletionRequest) : self
          if req.output_schema
            # Rust warns here; Crystal has no logger contract, so preserve behavior by ignoring the schema.
          end

          params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new(
            req.model || default_model,
            req,
            gateway: "groq",
          )
          # The shared conversion rejects a request with an encode failure; the
          # adapter reports it as the request failure it is (`plans/v43.md`
          # Phase 4 — the stand-in families retire into the unified type).
          messages =
            begin
              Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params).messages
            rescue error : Crig::EncodeError
              raise error.into_provider_error
            end

          tool_choice = req.tool_choice.try do |choice|
            case choice.kind
            in .auto?     then Crig::Providers::OpenAI::Chat::ToolChoice.auto
            in .none?     then Crig::Providers::OpenAI::Chat::ToolChoice.none
            in .required? then Crig::Providers::OpenAI::Chat::ToolChoice.required
            in .specific?
              # Groq answers a specific function tool choice with an error, so
              # the request is refused while it is built (upstream
              # `ProviderError::Request`; the Chat wire carries the same
              # refusal for the model path).
              raise Crig::ProviderError.request("Groq does not support specific function tool choice")
            end
          end

          additional_params = req.additional_params.try do |value|
            GroqAdditionalParameters.from_json_value(value)
          end

          new(
            req.model || default_model,
            messages,
            req.temperature,
            req.tools.map { |tool| Crig::Providers::OpenAI::Chat::ToolDefinition.from_tool(tool) },
            tool_choice,
            additional_params,
            false,
            nil,
          )
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "model", @model
            json.field "messages" do
              json.array do
                @messages.each(&.to_json_value.to_json(json))
              end
            end
            json.field "temperature", @temperature unless @temperature.nil?
            unless @tools.empty?
              json.field "tools" do
                json.array do
                  @tools.each(&.to_json_value.to_json(json))
                end
              end
            end
            json.field "tool_choice", @tool_choice.try(&.to_wire) unless @tool_choice.nil?
            @additional_params.try(&.write_fields(json))
            json.field "stream", @stream
            if stream_options = @stream_options
              json.field "stream_options" { stream_options.to_json(json) }
            end
          end
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = GROQ_API_BASE_URL)
        end

        def self.new(api_key : String, base_url : String = GROQ_API_BASE_URL) : self
          new(Crig::BearerAuth.new(api_key), base_url)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = ENV["GROQ_API_KEY"]? || raise "GROQ_API_KEY not set"
          new(api_key, GROQ_API_BASE_URL)
        end

        def self.from_val(input : String) : self
          new(input, GROQ_API_BASE_URL)
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        def transcription_model(model : String) : TranscriptionModel
          TranscriptionModel.new(self, model)
        end

        def post_json(path : String, body : String, accept : String = "application/json") : HTTP::Client::Response
          HTTP::Client.exec(
            "POST",
            build_uri(path),
            headers: HTTP::Headers{
              "Authorization" => "Bearer #{@api_key.token}",
              "Content-Type"  => "application/json",
              "Accept"        => accept,
            },
            body: body,
          )
        end

        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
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

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # A unary turn goes through the v0.43 wire with Groq's dialect quirks
        # (upstream #2538): one decoder for both reply shapes, the legacy
        # output cap, the compound-tool/reasoning body rewrite, and the
        # transport's status/headers/request id on a refusal.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          # Pass-through parameters are validated before they travel.
          if params = request.additional_params
            GroqAdditionalParameters.from_json_value(params)
          end

          span = Crig::Span.chat_span("groq", @model, request.preamble, nil)
          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
            provider: "groq",
            model: @model,
            base_url: @client.base_url,
            quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.groq,
            headers: {"Authorization" => "Bearer #{@client.api_key.token}"},
            request_id_header: "x-request-id",
          )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        # A streamed turn goes through the same wire as a unary one (upstream
        # #2538): the wire decodes Groq's event stream (its `reasoning` key
        # included) into typed events, and `WireChoices` presents them as the
        # legacy choice sequence with the folded turn as the terminal record.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end

      struct TranscriptionModel
        include Crig::TranscriptionModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def transcription_request : Crig::TranscriptionRequestBuilder
          Crig::TranscriptionRequestBuilder.new(self)
        end

        def transcription(request : Crig::TranscriptionRequest)
          io = IO::Memory.new
          form = HTTP::FormData::Builder.new(io)
          form.field("model", @model)
          form.file("file", IO::Memory.new(request.data), HTTP::FormData::FileMetadata.new(filename: request.filename))
          form.field("language", request.language) if request.language
          form.field("prompt", request.prompt) if request.prompt
          form.field("temperature", request.temperature.to_s) if request.temperature
          if additional_params = request.additional_params
            additional_params.as_h.each do |key, value|
              form.field(key, value.to_s)
            end
          end
          form.finish

          response = HTTP::Client.exec(
            "POST",
            @client.build_uri("/audio/transcriptions"),
            headers: HTTP::Headers{
              "Authorization" => "Bearer #{@client.api_key.token}",
              "Content-Type"  => form.content_type,
              "Accept"        => "application/json",
            },
            body: io.to_s,
          )
          body = response.body
          raise Crig::TranscriptionError.from_http_response(response.status_code, body, response.headers) if response.status_code >= 400

          parsed = JSON.parse(body)
          if message = parsed["message"]?.try(&.as_s?)
            raise Crig::TranscriptionError.new(message)
          end

          response_body = Crig::Providers::OpenAI::TranscriptionResponse.from_json(body)
          response_body.to_crig_response
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Groq::CompletionModel)
        include Crig::TranscriptionClient(Crig::Providers::Groq::TranscriptionModel)
      end
    end
  end
end

require "./groq/model_listing"
