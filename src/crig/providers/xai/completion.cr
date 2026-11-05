module Crig
  module Providers
    module XAI
      GROK_2_1212        = "grok-2-1212"
      GROK_2_VISION_1212 = "grok-2-vision-1212"
      GROK_3             = "grok-3"
      GROK_3_FAST        = "grok-3-fast"
      GROK_3_MINI        = "grok-3-mini"
      GROK_3_MINI_FAST   = "grok-3-mini-fast"
      GROK_2_IMAGE_1212  = "grok-2-image-1212"
      GROK_4             = "grok-4-0709"

      struct CompletionResponse
        include JSON::Serializable

        getter id : String
        getter model : String
        @[JSON::Field(converter: JSON::ArrayConverter(Crig::Providers::OpenAI::OutputConverter))]
        getter output : Array(Crig::Providers::OpenAI::Output)
        getter created : Int64 = 0_i64
        getter object : String = ""
        getter status : String?
        getter usage : Crig::Providers::OpenAI::ResponsesUsage?

        def initialize(
          @id : String,
          @model : String,
          @output : Array(Crig::Providers::OpenAI::Output),
          @created : Int64 = 0_i64,
          @object : String = "",
          @status : String? = nil,
          @usage : Crig::Providers::OpenAI::ResponsesUsage? = nil,
        )
        end

        def to_crig_response : Crig::Completion::CompletionResponse(self)
          content = @output.flat_map(&.to_assistant_content)
          choice = Crig::OneOrMany(Crig::Completion::AssistantContent).many(content)
          raise Crig::ProviderError.response("Response contained no output") unless choice

          Crig::Completion::CompletionResponse(self).new(
            choice,
            @usage.try(&.to_crig_usage) || Crig::Completion::Usage.new,
            self,
            response_id: @id,
            model: @model,
            provider: "xai",
          )
        end
      end

      struct XAICompletionRequest
        getter model : String
        getter input : Array(Message)
        getter temperature : Float64?
        getter max_output_tokens : Int64?
        getter tools : Array(ToolDefinition)
        getter tool_choice : JSON::Any?
        getter additional_params : JSON::Any?
        getter? strict_tools : Bool

        def initialize(
          @model : String,
          @input : Array(Message),
          @temperature : Float64? = nil,
          @max_output_tokens : Int64? = nil,
          @tools : Array(ToolDefinition) = [] of ToolDefinition,
          @tool_choice : JSON::Any? = nil,
          @additional_params : JSON::Any? = nil,
          @strict_tools : Bool = false,
        )
        end

        def self.from_request(default_model : String, request : Crig::Completion::Request::CompletionRequest, strict_tools : Bool = false) : self
          model = request.model || default_model
          input = [] of Message
          if preamble = request.preamble
            input << Message.system(preamble)
          end
          chat_history_with_documents(request).each do |message|
            input.concat(Message.from_completion_message(message))
          end

          tool_choice = request.tool_choice.try do |choice|
            case choice.kind
            when .auto?     then JSON::Any.new("auto")
            when .none?     then JSON::Any.new("none")
            when .required? then JSON::Any.new("required")
            when .specific?
              name = choice.function_names.first? || raise Crig::ProviderError.request("xAI requires a function name for a specific tool choice")
              OpenAI.build_json_any { |json| json.object { json.field "type", "function"; json.field "name", name } }
            end
          end

          new(
            model,
            input,
            request.temperature,
            request.max_tokens,
            request.tools.map { |tool| definition = ToolDefinition.from(tool); strict_tools ? definition.with_strict : definition },
            tool_choice,
            request.additional_params,
            strict_tools,
          )
        end

        private def self.chat_history_with_documents(request : Crig::Completion::Request::CompletionRequest) : Array(Crig::Completion::Message)
          history = request.chat_history.dup
          if documents = request.normalized_documents
            insert_at = history.index { |message| !message.role.system? } || history.size
            history.insert(insert_at, documents)
          end
          history
        end

        def to_json_value : JSON::Any
          payload = OpenAI.build_json_any do |json|
            json.object do
              json.field "model", @model
              json.field "input" do
                json.array do
                  @input.each(&.to_json_value.to_json(json))
                end
              end
              if temperature = @temperature
                json.field "temperature", temperature
              end
              if max_output_tokens = @max_output_tokens
                json.field "max_output_tokens", max_output_tokens
              end
              unless @tools.empty?
                json.field "tools" do
                  json.array do
                    @tools.each(&.to_json.to_json(json))
                  end
                end
              end
              if tool_choice = @tool_choice
                json.field "tool_choice" do
                  tool_choice.to_json(json)
                end
              end
            end
          end

          if additional_params = @additional_params
            extra = additional_params.as_h.dup
            additional_tools = extra.delete("tools").try(&.as_a?) || [] of JSON::Any
            tools = @tools.map { |tool| JSON.parse(tool.to_json) } + additional_tools.map { |tool| @strict_tools ? ToolDefinition.normalize_strict(tool) : tool }
            merged = OpenAI.merge_json_hashes(payload.as_h, extra)
            merged["tools"] = JSON.parse(tools.to_json) unless tools.empty?
            JSON.parse(merged.to_json)
          else
            payload
          end
        end
      end

      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String
        getter? strict_tools : Bool

        def initialize(@client : Client, @model : String, @strict_tools : Bool = false)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def self.with_model(client : Client, model : String) : self
          new(client, model)
        end

        def with_model(model : String) : self
          self.class.new(@client, model, @strict_tools)
        end

        def with_strict_tools : self
          self.class.new(@client, @model, true)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        def completion(request : Crig::Completion::Request::CompletionRequest)
          payload = build_request(request).to_json_value

          Crig::Providers::Internal::GenericCompletionModel.send_completion_request(
            @client,
            "/v1/responses",
            payload.to_json,
            "xai",
            @model,
            request.preamble,
          ) do |body|
            parsed = ApiResponse(CompletionResponse).from_json_value(body) { |value| CompletionResponse.from_json(value.to_json) }
            if error = parsed.error
              raise Crig::ProviderError.provider(error.message)
            end
            response_body = parsed.ok || raise Crig::ProviderError.response("xAI response did not include a success payload")
            response_body.to_crig_response
          end
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          XAI.send_xai_streaming_request(@client, @model, build_request(request))
        end

        # A request the adapter cannot build is reported as the request failure
        # it is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        private def build_request(request : Crig::Completion::Request::CompletionRequest) : XAICompletionRequest
          XAICompletionRequest.from_request(@model, request, @strict_tools)
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::XAI::CompletionModel)
      end
    end
  end
end
