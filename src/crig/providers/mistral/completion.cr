module Crig
  module Providers
    module Mistral
      CODESTRAL       = "codestral-latest"
      MISTRAL_LARGE   = "mistral-large-latest"
      PIXTRAL_LARGE   = "pixtral-large-latest"
      MISTRAL_SABA    = "mistral-saba-latest"
      MINISTRAL_3B    = "ministral-3b-latest"
      MINISTRAL_8B    = "ministral-8b-latest"
      MISTRAL_SMALL   = "mistral-small-latest"
      PIXTRAL_SMALL   = "pixtral-12b-2409"
      MISTRAL_NEMO    = "open-mistral-nemo"
      CODESTRAL_MAMBA = "open-codestral-mamba"

      struct AssistantContent
        include JSON::Serializable

        getter text : String

        def initialize(@text : String)
        end

        def self.from_string(text : String) : self
          new(text)
        end
      end

      enum ToolResultContentType
        Text

        def to_wire : String
          "text"
        end
      end

      struct ToolResultContent
        getter type : ToolResultContentType
        getter text : String

        def initialize(@text : String, @type : ToolResultContentType = ToolResultContentType::Text)
        end

        def self.from_string(text : String) : self
          new(text)
        end
      end

      enum UserContent
        Text
      end

      enum ToolType
        Function

        def to_wire : String
          "function"
        end
      end

      struct Function
        getter name : String
        getter arguments : JSON::Any
        getter? arguments_valid : Bool

        def initialize(@name : String, @arguments : JSON::Any, @arguments_valid : Bool = true)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "name", @name
            json.field "arguments", @arguments.to_json
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          raw_arguments = hash["arguments"]
          if text = raw_arguments.as_s?
            begin
              new(hash["name"].as_s, JSON.parse(text))
            rescue JSON::ParseException
              new(hash["name"].as_s, JSON::Any.new(nil), false)
            end
          else
            new(hash["name"].as_s, raw_arguments)
          end
        end
      end

      struct ToolCall
        getter id : String
        getter type : ToolType
        getter function : Function

        def initialize(@id : String, @function : Function, @type : ToolType = ToolType::Function)
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(hash["id"].as_s, Function.from_json_value(hash["function"]))
        end

        def self.from_core(tool_call : Crig::Completion::ToolCall) : self
          new(tool_call.id, Function.new(tool_call.function.name, tool_call.function.arguments))
        end

        def arguments_valid? : Bool
          @function.arguments_valid?
        end
      end

      struct ToolDefinition
        getter type : String
        getter function : Crig::Completion::ToolDefinition

        def initialize(@function : Crig::Completion::ToolDefinition, @type : String = "function")
        end

        def self.from_core(tool : Crig::Completion::ToolDefinition) : self
          new(tool)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "type", @type
            json.field "function" { @function.to_json(json) }
          end
        end
      end

      struct Message
        enum Kind
          User
          Assistant
          System
          Tool
        end

        getter kind : Kind
        getter content : String
        getter content_chunks : JSON::Any?
        getter tool_calls : Array(ToolCall)
        getter? prefix : Bool
        getter name : String?
        getter tool_call_id : String?

        def initialize(
          @kind : Kind,
          @content : String,
          @tool_calls : Array(ToolCall) = [] of ToolCall,
          @prefix : Bool = false,
          @name : String? = nil,
          @tool_call_id : String? = nil,
          @content_chunks : JSON::Any? = nil,
        )
        end

        def self.user(content : String) : self
          new(Kind::User, content)
        end

        def self.user_chunks(chunks : JSON::Any) : self
          new(Kind::User, "", content_chunks: chunks)
        end

        def self.assistant(content : String, tool_calls : Array(ToolCall) = [] of ToolCall, prefix : Bool = false) : self
          new(Kind::Assistant, content, tool_calls, prefix)
        end

        def self.system(content : String) : self
          new(Kind::System, content)
        end

        def self.tool(name : String, content : String, tool_call_id : String) : self
          new(Kind::Tool, content, name: name, tool_call_id: tool_call_id)
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          role = hash["role"].as_s
          case role
          when "user"
            user(hash["content"].as_s)
          when "assistant"
            assistant(
              assistant_text_content(hash["content"]?),
              hash["tool_calls"]?.try(&.as_a.map { |entry| ToolCall.from_json_value(entry) }) || [] of ToolCall,
              hash["prefix"]?.try(&.as_bool?) || false,
            )
          when "system"
            system(hash["content"].as_s)
          when "tool"
            tool(hash["name"].as_s, hash["content"].as_s, hash["tool_call_id"].as_s)
          else
            raise Crig::ProviderError.response("Unknown Mistral message role: #{role}")
          end
        end

        private def self.assistant_text_content(content : JSON::Any?) : String
          return "" unless content
          return content.as_s? || "" unless content.raw.is_a?(Array)

          content.as_a.compact_map do |part|
            part.as_h?.try { |hash| hash["text"]?.try(&.as_s?) }
          end.join
        end

        def invalid_tool_calls? : Bool
          @tool_calls.any? { |tool_call| !tool_call.arguments_valid? }
        end

        def without_invalid_tool_calls : self
          return self unless @kind.assistant?
          self.class.new(@kind, @content, @tool_calls.select(&.arguments_valid?), @prefix, @name, @tool_call_id)
        end

        def self.from_core_message(message : Crig::Completion::Message) : Array(self)
          return convert_user_message(message) if message.role.user?
          convert_assistant_message(message)
        end

        # ameba:disable Metrics/CyclomaticComplexity
        private def self.convert_user_message(message : Crig::Completion::Message) : Array(self)
          tool_result_messages = [] of self
          other_messages = [] of self

          message.content.each do |entry|
            content = entry.as(Crig::Completion::UserContent)
            if content.kind.tool_result?
              tool_result = content.tool_result || raise Crig::Completion::MessageError.new("Missing tool result content")
              call_id = tool_result.call_id || tool_result.id
              content_text = tool_result.content.to_a.compact_map(&.text).join(&.text)
              tool_result_messages << tool(tool_result.id, content_text, call_id)
            elsif content.kind.text?
              text = content.text || raise Crig::Completion::MessageError.new("Missing user text content")
              other_messages << user(text.text)
            elsif content.kind.image?
              image = content.image || raise Crig::Completion::MessageError.new("Missing Mistral user image content")
              other_messages << user_chunks(Crig::Providers::OpenAI.build_json_any do |json|
                json.array do
                  json.object do
                    json.field "type", "image_url"
                    json.field "image_url" do
                      json.object { json.field "url", image.try_into_url }
                    end
                  end
                end
              end)
            elsif content.kind.audio?
              audio = content.audio || raise Crig::Completion::MessageError.new("Missing Mistral user audio content")
              data = audio.data.string_value
              unless audio.data.kind.base64? && data
                raise Crig::Completion::MessageError.new("Mistral audio content must use base64 data")
              end
              other_messages << user_chunks(Crig::Providers::OpenAI.build_json_any do |json|
                json.array do
                  json.object do
                    json.field "type", "input_audio"
                    json.field "input_audio", data
                  end
                end
              end)
            elsif content.kind.document?
              document = content.document || raise Crig::Completion::MessageError.new("Missing Mistral user document content")
              file_id = document.data.string_value
              if document.data.kind.file_id? && file_id
                other_messages << user_chunks(Crig::Providers::OpenAI.build_json_any do |json|
                  json.array do
                    json.object do
                      json.field "type", "file"
                      json.field "file_id", file_id
                    end
                  end
                end)
              elsif document.data.kind.raw? && (bytes = document.data.bytes_value)
                media_type = document.media_type || raise Crig::Completion::MessageError.new("Mistral inline document content requires a media type")
                url = "data:#{Crig::Completion::MimeType.document_to_mime_type(media_type)};base64,#{Base64.strict_encode(bytes)}"
                other_messages << user_chunks(Crig::Providers::OpenAI.build_json_any do |json|
                  json.array do
                    json.object do
                      json.field "type", "document_url"
                      json.field "document_url", url
                    end
                  end
                end)
              else
                raise Crig::Completion::MessageError.new("Mistral document content must use a file ID or raw bytes")
              end
            else
              raise Crig::Completion::MessageError.new("Unsupported Mistral user content: #{content.kind}")
            end
          end

          if other_messages.size > 1 && other_messages.any?(&.content_chunks)
            chunks = Crig::Providers::OpenAI.build_json_any do |json|
              json.array do
                other_messages.each do |other|
                  if parts = other.content_chunks
                    parts.as_a.each(&.to_json(json))
                  else
                    json.object do
                      json.field "type", "text"
                      json.field "text", other.content
                    end
                  end
                end
              end
            end
            tool_result_messages << user_chunks(chunks)
          else
            tool_result_messages.concat(other_messages)
          end
          tool_result_messages
        end

        private def self.convert_assistant_message(message : Crig::Completion::Message) : Array(self)
          text_content = [] of Crig::Completion::Text
          tool_calls = [] of Crig::Completion::ToolCall

          message.content.each do |entry|
            content = entry.as(Crig::Completion::AssistantContent)
            case content.kind
            in .text?
              text = content.text || raise Crig::Completion::MessageError.new("Missing assistant text content")
              text_content << text
            in .tool_call?
              tool_call = content.tool_call || raise Crig::Completion::MessageError.new("Missing assistant tool-call content")
              tool_calls << tool_call
            in .reasoning?
            in .image?
              raise Crig::Completion::MessageError.new("Image content is not currently supported on Mistral via Crig")
            in .opaque?
              raise Crig::EncodeError.request("Opaque assistant content requires target-aware history replay")
            end
          end

          return [] of self if text_content.empty? && tool_calls.empty?

          [assistant(text_content.join(&.text), tool_calls.map { |tool_call| ToolCall.from_core(tool_call) }, false)]
        end

        def to_core_message : Crig::Completion::Message
          case @kind
          in .user?
            Crig::Completion::Message.user(@content)
          in .assistant?
            parts = [] of Crig::Completion::AssistantContent
            parts << Crig::Completion::AssistantContent.text(@content) unless @content.empty?
            @tool_calls.each do |call|
              parts << Crig::Completion::AssistantContent.tool_call(call.id, call.function.name, call.function.arguments)
            end
            Crig::Completion::Message.new(
              Crig::Completion::Message::Role::Assistant,
              Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
                parts.map { |part| part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
              ),
            )
          in .tool?
            name = @name || raise Crig::ProviderError.response("Missing Mistral tool name")
            tool_call_id = @tool_call_id || raise Crig::ProviderError.response("Missing Mistral tool_call_id")
            Crig::Completion::Message.user(
              Crig::OneOrMany(Crig::Completion::UserContent).one(
                Crig::Completion::UserContent.tool_result_with_call_id(
                  name,
                  tool_call_id,
                  Crig::OneOrMany(Crig::Completion::ToolResultContent).one(Crig::Completion::ToolResultContent.text(@content))
                )
              )
            )
          in .system?
            Crig::Completion::Message.user(@content)
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            case @kind
            in .user?
              json.field "role", "user"
              json.field "content", @content_chunks || @content
            in .assistant?
              json.field "role", "assistant"
              json.field "content", @content
              unless @tool_calls.empty?
                json.field "tool_calls" do
                  json.array do
                    @tool_calls.each do |tool_call|
                      json.object do
                        json.field "id", tool_call.id
                        json.field "type", tool_call.type.to_wire
                        json.field "function" { tool_call.function.to_json(json) }
                      end
                    end
                  end
                end
              end
              json.field "prefix", @prefix
            in .system?
              json.field "role", "system"
              json.field "content", @content
            in .tool?
              json.field "role", "tool"
              json.field "name", @name
              json.field "content", @content
              json.field "tool_call_id", @tool_call_id
            end
          end
        end
      end

      struct Choice
        getter index : Int32
        getter message : Message
        getter logprobs : JSON::Any?
        getter finish_reason : String

        def initialize(@index : Int32, @message : Message, @finish_reason : String, @logprobs : JSON::Any? = nil)
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          finish_reason = hash["finish_reason"].as_s
          message = Message.from_json_value(hash["message"])

          if message.invalid_tool_calls?
            if finish_reason == "length"
              message = message.without_invalid_tool_calls
            else
              raise Crig::ProviderError.response("Mistral returned malformed tool arguments for a completed response")
            end
          end

          new(
            hash["index"].as_i,
            message,
            finish_reason,
            hash["logprobs"]?,
          )
        end
      end

      struct CompletionResponse
        getter id : String
        getter object : String
        getter created : Int64
        getter model : String
        getter system_fingerprint : String?
        getter choices : Array(Choice)
        getter usage : Usage?

        def initialize(
          @id : String,
          @object : String,
          @created : Int64,
          @model : String,
          @choices : Array(Choice),
          @usage : Usage? = nil,
          @system_fingerprint : String? = nil,
        )
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            hash["id"].as_s,
            hash["object"].as_s,
            hash["created"].as_i64,
            hash["model"].as_s,
            hash["choices"].as_a.map { |entry| Choice.from_json_value(entry) },
            hash["usage"]?.try { |entry| Usage.from_json(entry.to_json) },
            hash["system_fingerprint"]?.try(&.as_s?),
          )
        end

        def self.new(pull : JSON::PullParser)
          from_json_value(JSON.parse(pull.read_raw))
        end

        def token_usage : Crig::Completion::Usage?
          @usage.try(&.token_usage)
        end

        def to_completion_response : Crig::Completion::CompletionResponse(self)
          choice = @choices.first? || raise Crig::ProviderError.response("Response contained no choices")
          raise Crig::ProviderError.response("Response did not contain a valid message or tool call") unless choice.message.kind.assistant?

          content = [] of Crig::Completion::AssistantContent
          content << Crig::Completion::AssistantContent.text(choice.message.content) unless choice.message.content.empty?
          choice.message.tool_calls.each do |call|
            content << Crig::Completion::AssistantContent.tool_call(call.id, call.function.name, call.function.arguments)
          end
          raise Crig::ProviderError.response("Response contained no message or tool call (empty)") if content.empty?

          Crig::Completion::CompletionResponse(self).new(
            Crig::OneOrMany(Crig::Completion::AssistantContent).many(content),
            @usage.try(&.token_usage) || Crig::Completion::Usage.new,
            self,
            response_id: @id,
            model: @model,
            finish_reason: Crig::Completion::FinishReason.from_wire(choice.finish_reason),
            provider: "mistral",
          )
        end
      end

      def self.assistant_content_to_streaming_choice(content : Crig::Completion::AssistantContent) : Crig::RawStreamingChoice(CompletionResponse)?
        case content.kind
        in .text?
          text = content.text || raise Crig::ProviderError.response("Missing assistant text content")
          Crig::RawStreamingChoice(CompletionResponse).message(text.text)
        in .tool_call?
          tool_call = content.tool_call || raise Crig::ProviderError.response("Missing assistant tool-call content")
          Crig::RawStreamingChoice(CompletionResponse).tool_call(
            Crig::RawStreamingToolCall.new(tool_call.id, tool_call.function.name, tool_call.function.arguments)
          )
        in .reasoning?
          nil
        in .image?
          raise Crig::ProviderError.response("Image content is not supported on Mistral via Crig")
        in .opaque?
          raise Crig::EncodeError.request("Opaque assistant content requires target-aware history replay")
        end
      end

      struct MistralCompletionRequest
        getter model : String
        getter messages : Array(Message)
        getter temperature : Float64?
        getter tools : Array(ToolDefinition)
        getter tool_choice : JSON::Any?
        getter additional_params : JSON::Any?

        def initialize(
          @model : String,
          @messages : Array(Message),
          @temperature : Float64? = nil,
          @tools : Array(ToolDefinition) = [] of ToolDefinition,
          @tool_choice : JSON::Any? = nil,
          @additional_params : JSON::Any? = nil,
        )
        end

        def self.from_request(default_model : String, req : Crig::Completion::Request::CompletionRequest) : self
          model = req.model || default_model
          full_history = [] of Message
          if preamble = req.preamble
            full_history << Message.system(preamble)
          end
          if docs = req.normalized_documents
            Message.from_core_message(docs).each { |item| full_history << item }
          end
          req.chat_history.each do |message|
            Message.from_core_message(message).each { |item| full_history << item }
          end
          raise Crig::EncodeError.request("Mistral request has no provider-compatible messages after conversion") if full_history.empty?

          tool_choice = req.tool_choice.try { |choice| mistral_tool_choice(choice) }

          new(
            model,
            full_history,
            req.temperature,
            req.tools.map { |tool| ToolDefinition.from_core(tool) },
            tool_choice,
            req.additional_params,
          )
        end

        private def self.mistral_tool_choice(choice : Crig::Completion::ToolChoice) : JSON::Any
          if choice.auto?
            JSON.parse(%("auto"))
          elsif choice.none?
            JSON.parse(%("none"))
          elsif choice.required?
            JSON.parse(%("any"))
          elsif choice.specific? && choice.function_names.size == 1
            JSON.parse(%({"type":"function","function":{"name":#{choice.function_names.first.to_json}}}))
          else
            raise Crig::EncodeError.request("Mistral requires exactly one function name for a specific tool choice")
          end
        end

        def to_json_value : JSON::Any
          payload = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "model", @model
              json.field "messages" do
                json.array do
                  @messages.each(&.to_json(json))
                end
              end
              json.field "temperature", @temperature unless @temperature.nil?
              unless @tools.empty?
                json.field "tools" do
                  json.array do
                    @tools.each(&.to_json(json))
                  end
                end
              end
              if tool_choice = @tool_choice
                json.field "tool_choice", tool_choice
              end
            end
          end

          finalized = if additional_params = @additional_params
                        JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(payload.as_h, additional_params.as_h).to_json)
                      else
                        payload
                      end
          finalized = finalize_request_content(finalized)
          relax_tool_choice_for_structured_output(finalized)
        end

        private def finalize_request_content(payload : JSON::Any) : JSON::Any
          body = payload.as_h
          messages = body["messages"]?.try(&.as_a?) || return payload

          messages.each do |message|
            message_hash = message.as_h
            content = message_hash["content"]?
            next unless content && content.as_a?
            parts = content.as_a
            converted = [] of JSON::Any
            all_text = true

            parts.each do |part|
              converted_part, text_part = convert_request_part(part)
              converted << converted_part
              all_text &&= text_part
            end

            message_hash["content"] = if all_text
                                        JSON::Any.new(converted.map(&.["text"].as_s).join)
                                      else
                                        JSON::Any.new(converted)
                                      end
          end
          JSON::Any.new(body)
        end

        private def convert_request_part(part : JSON::Any) : Tuple(JSON::Any, Bool)
          part_hash = part.as_h? || raise Crig::EncodeError.request("Mistral request content part is untyped")
          type = part_hash["type"]?.try(&.as_s?) || raise Crig::EncodeError.request("Mistral request content part is untyped")
          case type
          when "text", "refusal"
            key = type == "text" ? "text" : "refusal"
            text = part_hash[key]?.try(&.as_s?) || raise Crig::EncodeError.request("Mistral #{type} content is missing #{key}")
            {JSON.parse(%({"type":"text","text":#{text.to_json}})), true}
          when "image_url", "input_audio", "document_url", "file"
            {normalized_mistral_chunk(type, part_hash), false}
          when "video_url"
            raise Crig::EncodeError.request("Mistral does not support video_url content")
          else
            raise Crig::EncodeError.request("Mistral does not support content type: #{type}")
          end
        end

        private def normalized_mistral_chunk(type : String, part : Hash(String, JSON::Any)) : JSON::Any
          case type
          when "image_url"
            image = part["image_url"]? || raise Crig::EncodeError.request("Mistral image_url content is missing image_url")
            JSON.parse(%({"type":"image_url","image_url":#{image.to_json}}))
          when "input_audio"
            audio = part["input_audio"]? || raise Crig::EncodeError.request("Mistral input_audio content is missing input_audio")
            data = audio.as_s? || audio.as_h?.try(&.["data"]?).try(&.as_s?) || raise Crig::EncodeError.request("Mistral input_audio content is missing audio data")
            JSON.parse(%({"type":"input_audio","input_audio":#{data.to_json}}))
          when "document_url"
            url = part["document_url"]?.try(&.as_s?) || raise Crig::EncodeError.request("Mistral document_url content is missing document_url")
            name = part["document_name"]?.try(&.as_s?)
            JSON.parse(name ? %({"type":"document_url","document_url":#{url.to_json},"document_name":#{name.to_json}}) : %({"type":"document_url","document_url":#{url.to_json}}))
          else
            file_id = part["file_id"]?.try(&.as_s?) || raise Crig::EncodeError.request("Mistral file content is missing file_id")
            JSON.parse(%({"type":"file","file_id":#{file_id.to_json}}))
          end
        end

        private def relax_tool_choice_for_structured_output(payload : JSON::Any) : JSON::Any
          body = payload.as_h
          has_tools = !(body["tools"]?.try(&.as_a?) || [] of JSON::Any).empty?
          format_type = body["response_format"]?.try(&.as_h?).try(&.["type"]?).try(&.as_s?)
          forced_choice = body["tool_choice"]?.try { |choice| choice.as_s? != "auto" && choice.as_s? != "none" }

          if has_tools && forced_choice && (format_type == "json_schema" || format_type == "json_object")
            body["tool_choice"] = JSON.parse(%("auto"))
          end
          JSON::Any.new(body)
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

        # A request the model cannot build is reported as the request failure
        # it is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        private def request_body(request : Crig::Completion::Request::CompletionRequest) : MistralCompletionRequest
          MistralCompletionRequest.from_request(@model, request)
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        def completion(request : Crig::Completion::Request::CompletionRequest)
          payload = request_body(request).to_json_value

          Crig::Providers::Internal::GenericCompletionModel.send_completion_request(
            @client,
            "/v1/chat/completions",
            payload.to_json,
            "mistral",
            @model,
            request.preamble,
            request_id_header: "mistral-correlation-id",
          ) do |parsed|
            body = ApiResponse(CompletionResponse).from_json_value(parsed) { |value| CompletionResponse.from_json(value.to_json) }
            if error = body.error
              raise Crig::ProviderError.provider(error.message)
            end
            response_body = body.ok || raise Crig::ProviderError.response("Mistral response did not include a success payload")
            response_body.to_completion_response
          end
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          response = completion(request)
          raw_choices = [] of Crig::RawStreamingChoice(CompletionResponse)
          response.choice.each do |content|
            if choice = Crig::Providers::Mistral.assistant_content_to_streaming_choice(content)
              raw_choices << choice
            end
          end
          raw_choices << Crig::RawStreamingChoice(CompletionResponse).final_response(response.raw_response)
          Crig::StreamingCompletionResponse(CompletionResponse).stream_raw_choices(raw_choices)
        end
      end
    end
  end
end
