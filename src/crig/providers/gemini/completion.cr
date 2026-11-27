require "base64"

module Crig
  module Providers
    module Gemini
      GEMINI_2_5_PRO_PREVIEW_06_05   = "gemini-2.5-pro-preview-06-05"
      GEMINI_2_5_PRO_PREVIEW_05_06   = "gemini-2.5-pro-preview-05-06"
      GEMINI_2_5_PRO_PREVIEW_03_25   = "gemini-2.5-pro-preview-03-25"
      GEMINI_2_5_FLASH_PREVIEW_04_17 = "gemini-2.5-flash-preview-04-17"
      GEMINI_2_5_PRO_EXP_03_25       = "gemini-2.5-pro-exp-03-25"
      GEMINI_2_5_FLASH               = "gemini-2.5-flash"
      GEMINI_2_5_FLASH_IMAGE         = "gemini-2.5-flash-image"
      GEMINI_3_FLASH_PREVIEW         = "gemini-3-flash-preview"
      GEMINI_3_8_FLASH               = "gemini-3.8-flash"
      GEMINI_3_1_FLASH_LITE_PREVIEW  = "gemini-3.1-flash-lite-preview"
      GEMINI_2_0_FLASH_LITE          = "gemini-2.0-flash-lite"
      GEMINI_2_0_FLASH               = "gemini-2.0-flash"

      enum ThinkingLevel
        Low
        Medium
        High
      end

      TEXT_DOCUMENT_MEDIA_TYPES = {
        Crig::Completion::DocumentMediaType::TXT,
        Crig::Completion::DocumentMediaType::RTF,
        Crig::Completion::DocumentMediaType::HTML,
        Crig::Completion::DocumentMediaType::CSS,
        Crig::Completion::DocumentMediaType::MARKDOWN,
        Crig::Completion::DocumentMediaType::CSV,
        Crig::Completion::DocumentMediaType::XML,
        Crig::Completion::DocumentMediaType::Javascript,
        Crig::Completion::DocumentMediaType::Python,
      }

      enum Role
        User
        Model

        def self.parse(value : String) : self
          case value
          when "user"  then User
          when "model" then Model
          else
            raise Crig::ProviderError.response("Unknown Gemini role: #{value}")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_s.downcase)
        end

        def self.new(pull : JSON::PullParser)
          parse(pull.read_string)
        end
      end

      struct Blob
        include JSON::Serializable

        @[JSON::Field(key: "mimeType")]
        getter mime_type : String
        getter data : String

        def initialize(@mime_type : String, @data : String)
        end
      end

      struct FileData
        include JSON::Serializable

        @[JSON::Field(key: "mimeType")]
        getter mime_type : String?
        @[JSON::Field(key: "fileUri")]
        getter file_uri : String

        def initialize(@file_uri : String, @mime_type : String? = nil)
        end
      end

      struct FunctionCall
        include JSON::Serializable

        getter name : String
        getter args : JSON::Any
        @[JSON::Field(emit_null: false)]
        getter id : String?

        def initialize(@name : String, @args : JSON::Any, @id : String? = nil)
        end

        def self.from_tool_call(tool_call : Crig::Completion::ToolCall) : self
          new(tool_call.function.name, tool_call.function.arguments, tool_call.provider.try(&.call_id))
        end
      end

      struct FunctionResponseInlineData
        include JSON::Serializable

        @[JSON::Field(key: "mimeType")]
        getter mime_type : String
        getter data : String
        @[JSON::Field(key: "displayName")]
        getter display_name : String?

        def initialize(@mime_type : String, @data : String, @display_name : String? = nil)
        end
      end

      struct FunctionResponsePart
        include JSON::Serializable

        @[JSON::Field(key: "inlineData")]
        getter inline_data : FunctionResponseInlineData?
        @[JSON::Field(key: "fileData")]
        getter file_data : FileData?

        def initialize(@inline_data : FunctionResponseInlineData? = nil, @file_data : FileData? = nil)
        end
      end

      struct FunctionResponse
        include JSON::Serializable

        getter name : String
        @[JSON::Field(emit_null: false)]
        getter id : String?
        getter response : JSON::Any?
        getter parts : Array(FunctionResponsePart)?

        def initialize(@name : String, @id : String? = nil, @response : JSON::Any? = nil, @parts : Array(FunctionResponsePart)? = nil)
        end
      end

      enum ExecutionLanguage
        LanguageUnspecified
        Python

        def self.parse(value : String) : self
          case value
          when "LANGUAGE_UNSPECIFIED" then LanguageUnspecified
          when "PYTHON"               then Python
          else
            raise Crig::ProviderError.response("Unknown Gemini execution language: #{value}")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(
            case self
            in .language_unspecified? then "LANGUAGE_UNSPECIFIED"
            in .python?               then "PYTHON"
            end
          )
        end

        def self.new(pull : JSON::PullParser)
          parse(pull.read_string)
        end
      end

      struct ExecutableCode
        include JSON::Serializable

        getter language : ExecutionLanguage
        getter code : String

        def initialize(@language : ExecutionLanguage, @code : String)
        end
      end

      enum CodeExecutionOutcome
        Unspecified
        Ok
        Failed
        DeadlineExceeded

        def self.parse(value : String) : self
          case value
          when "OUTCOME_UNSPECIFIED"       then Unspecified
          when "OUTCOME_OK"                then Ok
          when "OUTCOME_FAILED"            then Failed
          when "OUTCOME_DEADLINE_EXCEEDED" then DeadlineExceeded
          else
            raise Crig::ProviderError.response("Unknown Gemini code execution outcome: #{value}")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(
            case self
            in .unspecified?       then "OUTCOME_UNSPECIFIED"
            in .ok?                then "OUTCOME_OK"
            in .failed?            then "OUTCOME_FAILED"
            in .deadline_exceeded? then "OUTCOME_DEADLINE_EXCEEDED"
            end
          )
        end

        def self.new(pull : JSON::PullParser)
          parse(pull.read_string)
        end
      end

      struct CodeExecutionResult
        include JSON::Serializable

        getter outcome : CodeExecutionOutcome
        getter output : String?

        def initialize(@outcome : CodeExecutionOutcome, @output : String? = nil)
        end
      end

      struct PartKind
        enum Kind
          Text
          InlineData
          FunctionCall
          FunctionResponse
          FileData
          ExecutableCode
          CodeExecutionResult
        end

        getter kind : Kind
        getter text : String?
        getter inline_data : Blob?
        getter function_call : FunctionCall?
        getter function_response : FunctionResponse?
        getter file_data : FileData?
        getter executable_code : ExecutableCode?
        getter code_execution_result : CodeExecutionResult?

        def initialize(
          @kind : Kind,
          @text : String? = nil,
          @inline_data : Blob? = nil,
          @function_call : FunctionCall? = nil,
          @function_response : FunctionResponse? = nil,
          @file_data : FileData? = nil,
          @executable_code : ExecutableCode? = nil,
          @code_execution_result : CodeExecutionResult? = nil,
        )
        end

        def self.text(text : String) : self
          new(Kind::Text, text: text)
        end

        def self.inline_data(blob : Blob) : self
          new(Kind::InlineData, inline_data: blob)
        end

        def self.function_call(function_call : FunctionCall) : self
          new(Kind::FunctionCall, function_call: function_call)
        end

        def self.function_response(function_response : FunctionResponse) : self
          new(Kind::FunctionResponse, function_response: function_response)
        end

        def self.file_data(file_data : FileData) : self
          new(Kind::FileData, file_data: file_data)
        end

        def self.executable_code(executable_code : ExecutableCode) : self
          new(Kind::ExecutableCode, executable_code: executable_code)
        end

        def self.code_execution_result(code_execution_result : CodeExecutionResult) : self
          new(Kind::CodeExecutionResult, code_execution_result: code_execution_result)
        end

        def to_json(json : JSON::Builder) : Nil
          case @kind
          in .text?
            json.field "text", @text
          in .inline_data?
            json.field "inlineData", @inline_data
          in .function_call?
            json.field "functionCall", @function_call
          in .function_response?
            json.field "functionResponse", @function_response
          in .file_data?
            json.field "fileData", @file_data
          in .executable_code?
            json.field "executableCode", @executable_code
          in .code_execution_result?
            json.field "codeExecutionResult", @code_execution_result
          end
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def self.new(pull : JSON::PullParser)
          kind = nil
          text = nil
          inline_data = nil
          function_call = nil
          function_response = nil
          file_data = nil
          executable_code = nil
          code_execution_result = nil

          pull.read_begin_object
          until pull.kind.end_object?
            key = pull.read_object_key
            case key
            when "text"
              kind = Kind::Text
              text = pull.read_string
            when "inlineData"
              kind = Kind::InlineData
              inline_data = Blob.new(pull)
            when "functionCall"
              kind = Kind::FunctionCall
              function_call = FunctionCall.new(pull)
            when "functionResponse"
              kind = Kind::FunctionResponse
              function_response = FunctionResponse.new(pull)
            when "fileData"
              kind = Kind::FileData
              file_data = FileData.new(pull)
            when "executableCode"
              kind = Kind::ExecutableCode
              executable_code = ExecutableCode.new(pull)
            when "codeExecutionResult"
              kind = Kind::CodeExecutionResult
              code_execution_result = CodeExecutionResult.new(pull)
            else
              pull.skip
            end
          end
          pull.read_end_object

          case kind
          when Kind::Text
            text(text || "")
          when Kind::InlineData
            inline_data(inline_data.as(Blob))
          when Kind::FunctionCall
            function_call(function_call.as(FunctionCall))
          when Kind::FunctionResponse
            function_response(function_response.as(FunctionResponse))
          when Kind::FileData
            file_data(file_data.as(FileData))
          when Kind::ExecutableCode
            executable_code(executable_code.as(ExecutableCode))
          when Kind::CodeExecutionResult
            code_execution_result(code_execution_result.as(CodeExecutionResult))
          else
            raise Crig::ProviderError.response("Unknown Gemini part kind")
          end
        end
        # ameba:enable Metrics/CyclomaticComplexity
      end

      struct Part
        getter thought : Bool?
        getter thought_signature : String?
        getter part : PartKind
        getter additional_params : JSON::Any?

        def initialize(
          @part : PartKind,
          @thought : Bool? = nil,
          @thought_signature : String? = nil,
          @additional_params : JSON::Any? = nil,
        )
        end

        def self.text(text : String) : self
          new(PartKind.text(text), thought: false)
        end

        # This part with `signature` recorded on it (the signature Gemini put on
        # an answer text, replayed from the text's own extras).
        def with_thought_signature(signature : String?) : self
          self.class.new(@part, thought: @thought, thought_signature: signature, additional_params: @additional_params)
        end

        def self.from_user_content(content : Crig::Completion::UserContent) : self
          case content.kind
          in .text?
            text = content.text.try(&.text) || ""
            new(PartKind.text(text), thought: false)
          in .tool_result?
            tool_result_to_part(content.tool_result.as(Crig::Completion::ToolResult))
          in .image?
            image_part(content.image.as(Crig::Completion::Image))
          in .audio?
            audio_part(content.audio.as(Crig::Completion::Audio))
          in .video?
            video_part(content.video.as(Crig::Completion::Video))
          in .document?
            document_part(content.document.as(Crig::Completion::Document))
          end
        end

        # A reasoning part another service issued (or left unsealed) is dropped:
        # only reasoning Gemini issued is replayed. Every other part converts.
        def self.from_assistant_content(content : Crig::Completion::AssistantContent) : self?
          case content.kind
          in .text?
            text = content.text
            part = text(text.try(&.text) || "")
            # A signature Gemini put on an answer text part rides on the text
            # (upstream `GEMINI_TEXT_EXTRAS_KEY`), so the replay states it.
            if text && (signature = Crig::Providers::Gemini.text_thought_signature(text))
              part = part.with_thought_signature(signature)
            end
            part
          in .image?
            image_part(content.image.as(Crig::Completion::Image))
          in .tool_call?
            tool_call = content.tool_call.as(Crig::Completion::ToolCall)
            new(
              PartKind.function_call(FunctionCall.from_tool_call(tool_call)),
              thought: false,
              thought_signature: tool_call.signature,
            )
          in .reasoning?
            issuer = content.reasoning_issuer
            return unless issuer && Crig::Completion::Issuer.new(Crig::Providers::Gemini::ISSUER).accepts(issuer)

            reasoning = content.reasoning.as(Crig::Completion::Reasoning)
            new(
              PartKind.text(reasoning.display_text),
              thought: true,
              thought_signature: reasoning.first_signature,
            )
          in .opaque?
            raise Crig::EncodeError.request("Opaque assistant content requires target-aware history replay")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            # A part states whether it is a thought even when that is `false`:
            # upstream serializes `thought: Some(false)` rather than omitting it
            # (see the pinned transcription body in
            # `gemini/transcription/tests.rs`).
            unless (thought = @thought).nil?
              json.field "thought", thought
            end
            if signature = @thought_signature
              json.field "thoughtSignature", signature
            end
            @part.to_json(json)
            if params = @additional_params
              params.as_h.each do |key, value|
                json.field key do
                  value.to_json(json)
                end
              end
            end
          end
        end

        def self.new(pull : JSON::PullParser)
          thought = nil
          thought_signature = nil
          additional = {} of String => JSON::Any
          part_kind = nil

          pull.read_begin_object
          until pull.kind.end_object?
            key = pull.read_object_key
            case key
            when "thought"
              thought = pull.read_bool
            when "thoughtSignature"
              thought_signature = pull.read_string
            when "text", "inlineData", "functionCall", "functionResponse", "fileData", "executableCode", "codeExecutionResult"
              raw = build_single_field_json(key, pull)
              part_kind = PartKind.from_json(raw)
            else
              additional[key] = JSON::Any.new(pull)
            end
          end
          pull.read_end_object

          new(
            part_kind || raise(Crig::ProviderError.response("Gemini part missing payload")),
            thought: thought,
            thought_signature: thought_signature,
            additional_params: additional.empty? ? nil : JSON.parse(additional.to_json),
          )
        end

        private def self.build_single_field_json(key : String, pull : JSON::PullParser) : String
          String.build do |io|
            JSON.build(io) do |json|
              json.object do
                json.field key do
                  json.raw(pull.read_raw)
                end
              end
            end
          end
        end

        private def self.tool_result_to_part(tool_result : Crig::Completion::ToolResult) : self
          response_json = nil.as(JSON::Any?)
          parts = [] of FunctionResponsePart

          tool_result.content.each do |item|
            case item.kind
            in .text?
              text = item.text.try(&.text) || ""
              parsed = JSON::Any.new(text)
              response_json = if existing = response_json
                                merge_tool_result_response(existing, parsed)
                              else
                                JSON.parse(%({"result":#{parsed.to_json}}))
                              end
            in .image?
              parts << function_response_part_for_image(item.image.as(Crig::Completion::Image))
            in .json?
              parsed = item.json_value || JSON::Any.new(nil)
              response_json = if existing = response_json
                                merge_tool_result_response(existing, parsed)
                              else
                                JSON.parse(%({"result":#{parsed.to_json}}))
                              end
            end
          end

          new(
            PartKind.function_response(
              FunctionResponse.new(
                tool_result.name,
                tool_result.call_id,
                response: response_json,
                parts: parts.empty? ? nil : parts,
              )
            ),
            thought: false,
          )
        end

        private def self.merge_tool_result_response(existing : JSON::Any, parsed : JSON::Any) : JSON::Any
          object = existing.as_h.dup
          object["text"] = parsed
          JSON.parse(object.to_json)
        end

        private def self.function_response_part_for_image(image : Crig::Completion::Image) : FunctionResponsePart
          case image.data.kind
          in .base64?
            media_type = image.media_type || raise Crig::Completion::MessageError.new("Image media type is required for Gemini tool results")
            unless media_type.jpeg? || media_type.png? || media_type.webp?
              raise Crig::Completion::MessageError.new("Gemini tool-result image supported types are JPEG, PNG, and WEBP")
            end
            FunctionResponsePart.new(
              inline_data: FunctionResponseInlineData.new(
                Crig::Completion::MimeType.image_to_mime_type(media_type),
                image.data.string_value || "",
              )
            )
          in .url?
            raise Crig::Completion::MessageError.new("URL-backed images are not supported in Gemini tool results")
          in .raw?, .string?, .file_id?, .unknown?
            raise Crig::Completion::MessageError.new("Unsupported image source kind for tool results")
          end
        end

        private def self.image_part(image : Crig::Completion::Image) : self
          mime_type = image.media_type || raise Crig::Completion::MessageError.new("A mime type is required for image inputs to Gemini")
          source = image.data
          part_kind = case source.kind
                      in .base64?
                        PartKind.inline_data(
                          Blob.new(
                            Crig::Completion::MimeType.image_to_mime_type(mime_type),
                            source.string_value || "",
                          )
                        )
                      in .url?
                        PartKind.file_data(
                          FileData.new(
                            source.string_value || "",
                            mime_type: Crig::Completion::MimeType.image_to_mime_type(mime_type),
                          )
                        )
                      in .string?
                        raise Crig::Completion::MessageError.new("Strings cannot be used as image files!")
                      in .raw?
                        raise Crig::Completion::MessageError.new("Raw files not supported, encode as base64 first")
                      in .file_id?
                        raise Crig::Completion::MessageError.new("File IDs not supported for image inputs, use URL or base64")
                      in .unknown?
                        raise Crig::Completion::MessageError.new("Content has no body")
                      end

          new(part_kind, thought: false, additional_params: image.additional_params)
        end

        private def self.audio_part(audio : Crig::Completion::Audio) : self
          mime_type = audio.media_type || raise Crig::Completion::MessageError.new("A mime type is required for audio inputs to Gemini")
          source = audio.data
          part_kind = case source.kind
                      in .base64?
                        PartKind.inline_data(
                          Blob.new(
                            Crig::Completion::MimeType.audio_to_mime_type(mime_type),
                            source.string_value || "",
                          )
                        )
                      in .url?
                        PartKind.file_data(
                          FileData.new(
                            source.string_value || "",
                            mime_type: Crig::Completion::MimeType.audio_to_mime_type(mime_type),
                          )
                        )
                      in .string?
                        raise Crig::Completion::MessageError.new("Strings cannot be used as audio files!")
                      in .raw?
                        raise Crig::Completion::MessageError.new("Raw files not supported, encode as base64 first")
                      in .file_id?
                        raise Crig::Completion::MessageError.new("File IDs not supported for audio inputs, use URL or base64")
                      in .unknown?
                        raise Crig::Completion::MessageError.new("Content has no body")
                      end

          new(part_kind, thought: false, additional_params: audio.additional_params)
        end

        private def self.video_part(video : Crig::Completion::Video) : self
          source = video.data
          mime_type = video.media_type.try { |media_type| Crig::Completion::MimeType.video_to_mime_type(media_type) }
          part_kind = case source.kind
                      in .url?
                        url = source.string_value || ""
                        if !url.starts_with?("https://www.youtube.com") && mime_type.nil?
                          raise Crig::Completion::MessageError.new("A mime type is required for non-Youtube video file inputs to Gemini")
                        end
                        PartKind.file_data(FileData.new(url, mime_type: mime_type))
                      in .base64?
                        actual_mime_type = mime_type || raise(Crig::Completion::MessageError.new("A media type is expected for base64 encoded strings"))
                        PartKind.inline_data(Blob.new(actual_mime_type, source.string_value || ""))
                      in .string?
                        raise Crig::Completion::MessageError.new("Strings cannot be used as audio files!")
                      in .raw?
                        raise Crig::Completion::MessageError.new("Raw file data not supported, encode as base64 first")
                      in .file_id?
                        raise Crig::Completion::MessageError.new("File IDs not supported for video inputs, use URL or base64")
                      in .unknown?
                        raise Crig::Completion::MessageError.new("Media type for video is required for Gemini")
                      end

          new(part_kind, thought: false, additional_params: video.additional_params)
        end

        private def self.document_part(document : Crig::Completion::Document) : self
          media_type = document.media_type || raise Crig::Completion::MessageError.new("A mime type is required for document inputs to Gemini")
          source = document.data

          part_kind = if TEXT_DOCUMENT_MEDIA_TYPES.includes?(media_type)
                        text_document_part(media_type, source)
                      elsif media_type.code?
                        raise Crig::Completion::MessageError.new("Unsupported document media type #{media_type}")
                      else
                        binary_document_part(media_type, source)
                      end

          new(part_kind, thought: false)
        end

        private def self.text_document_part(media_type : Crig::Completion::DocumentMediaType, source : Crig::Completion::DocumentSourceKind) : PartKind
          case source.kind
          in .string?
            PartKind.text(source.string_value || "")
          in .base64?
            decoded = Base64.decode_string(source.string_value || "")
            PartKind.text(decoded)
          in .url?
            PartKind.file_data(
              FileData.new(
                source.string_value || "",
                mime_type: Crig::Completion::MimeType.document_to_mime_type(media_type),
              )
            )
          in .raw?
            raise Crig::Completion::MessageError.new("Raw files not supported, encode as base64 first")
          in .file_id?
            raise Crig::Completion::MessageError.new("File IDs not supported for document inputs, use URL or base64")
          in .unknown?
            raise Crig::Completion::MessageError.new("Document has no body")
          end
        end

        private def self.binary_document_part(media_type : Crig::Completion::DocumentMediaType, source : Crig::Completion::DocumentSourceKind) : PartKind
          mime_type = Crig::Completion::MimeType.document_to_mime_type(media_type)
          case source.kind
          in .url?
            PartKind.file_data(FileData.new(source.string_value || "", mime_type: mime_type))
          in .base64?, .string?
            PartKind.inline_data(Blob.new(mime_type, source.string_value || ""))
          in .raw?
            raise Crig::Completion::MessageError.new("Raw files not supported, encode as base64 first")
          in .file_id?
            raise Crig::Completion::MessageError.new("File IDs not supported for document inputs, use URL or base64")
          in .unknown?
            raise Crig::Completion::MessageError.new("Document has no body")
          end
        end
      end

      struct Content
        getter parts : Array(Part)
        getter role : Role?

        def initialize(@parts : Array(Part), @role : Role? = nil)
        end

        def self.from_message(msg : Crig::Completion::Message) : self
          case msg.role
          in .user?
            new(
              msg.content.to_a.compact_map { |content| content.as?(Crig::Completion::UserContent) }.map { |content| Part.from_user_content(content) },
              role: Role::User
            )
          in .assistant?
            new(
              msg.content.to_a.compact_map { |content| content.as?(Crig::Completion::AssistantContent) }.compact_map { |content| Part.from_assistant_content(content) },
              role: Role::Model
            )
          in .system?
            raise Crig::EncodeError.request("Gemini does not support System messages in chat history")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "parts", @parts
            if role = @role
              json.field "role", role
            end
          end
        end

        def self.new(pull : JSON::PullParser)
          parts = [] of Part
          role = nil

          pull.read_begin_object
          until pull.kind.end_object?
            key = pull.read_object_key
            case key
            when "parts"
              pull.read_begin_array
              until pull.kind.end_array?
                parts << Part.new(pull)
              end
              pull.read_end_array
            when "role"
              role = Role.new(pull)
            else
              pull.skip
            end
          end
          pull.read_end_object

          new(parts, role: role)
        end
      end

      class Schema
        include JSON::Serializable

        getter type : String
        getter format : String?
        getter description : String?
        getter nullable : Bool?
        @[JSON::Field(key: "enum")]
        getter enum_values : Array(String)?
        @[JSON::Field(key: "maxItems")]
        getter max_items : Int32?
        @[JSON::Field(key: "minItems")]
        getter min_items : Int32?
        getter properties : Hash(String, Schema)?
        getter required : Array(String)?
        getter items : Schema?

        def initialize(
          @type : String,
          @format : String? = nil,
          @description : String? = nil,
          @nullable : Bool? = nil,
          @enum_values : Array(String)? = nil,
          @max_items : Int32? = nil,
          @min_items : Int32? = nil,
          @properties : Hash(String, Schema)? = nil,
          @required : Array(String)? = nil,
          @items : Schema? = nil,
        )
        end

        def self.try_from(value : JSON::Any) : self
          flattened = Gemini.flatten_schema(value)
          object = flattened.as_h?
          raise Crig::EncodeError.request("Expected a JSON object for Schema") unless object

          props_source = schema_source_for_properties(object)
          schema_type = Gemini.infer_type(object)
          items = object["items"]?.try { |entry| try_from(entry) }
          items ||= Schema.new("string") if schema_type == "array" && items.nil?

          new(
            schema_type,
            format: object["format"]?.try(&.as_s?),
            description: object["description"]?.try(&.as_s?),
            nullable: object["nullable"]?.try(&.as_bool?) || Gemini.nullable_type?(object["type"]?),
            enum_values: object["enum"]?.try(&.as_a?).try { |entries| entries.compact_map(&.as_s?) },
            max_items: object["maxItems"]?.try(&.as_i?).try(&.to_i32),
            min_items: object["minItems"]?.try(&.as_i?).try(&.to_i32),
            properties: props_source["properties"]?.try(&.as_h?).try do |entries|
              entries.each_with_object({} of String => Schema) do |(key, entry), memo|
                memo[key] = try_from(entry)
              end
            end,
            required: props_source["required"]?.try(&.as_a?).try { |entries| entries.compact_map(&.as_s?) },
            items: items
          )
        end

        private def self.schema_source_for_properties(object : Hash(String, JSON::Any)) : Hash(String, JSON::Any)
          return object if object["properties"]?

          Gemini.extract_schema_from_composition(object["anyOf"]?) ||
            Gemini.extract_schema_from_composition(object["oneOf"]?) ||
            Gemini.extract_schema_from_composition(object["allOf"]?) ||
            object
        end
      end

      struct FunctionDeclaration
        include JSON::Serializable

        getter name : String
        getter description : String
        getter parameters : Schema?

        def initialize(@name : String, @description : String, @parameters : Schema? = nil)
        end
      end

      struct Tool
        include JSON::Serializable

        @[JSON::Field(key: "functionDeclarations")]
        getter function_declarations : Array(FunctionDeclaration)

        def initialize(@function_declarations : Array(FunctionDeclaration))
        end

        def self.from_tool_definition(tool : Crig::Completion::ToolDefinition) : self
          parameters = if tool.parameters == JSON.parse(%({"type":"object","properties":{}}))
                         nil
                       else
                         Schema.try_from(tool.parameters)
                       end

          new([FunctionDeclaration.new(tool.name.to_s, tool.description, parameters)])
        end

        def self.from_tool_definitions(tools : Array(Crig::Completion::ToolDefinition)) : self
          declarations = tools.map do |tool|
            parameters = if tool.parameters == JSON.parse(%({"type":"object","properties":{}}))
                           nil
                         else
                           Schema.try_from(tool.parameters)
                         end
            FunctionDeclaration.new(tool.name.to_s, tool.description, parameters)
          rescue ex
            raise Crig::EncodeError.request("Tool '#{tool.name}' could not be converted to a schema: #{ex.message}")
          end

          new(declarations)
        end
      end

      enum FunctionCallingModeTag
        Auto
        None
        Any
      end

      struct FunctionCallingMode
        getter mode : FunctionCallingModeTag
        getter allowed_function_names : Array(String)?

        def initialize(@mode : FunctionCallingModeTag, @allowed_function_names : Array(String)? = nil)
        end

        def self.from_tool_choice(value : Crig::Completion::ToolChoice) : self
          case value.kind
          in .auto?
            new(FunctionCallingModeTag::Auto)
          in .none?
            new(FunctionCallingModeTag::None)
          in .required?
            new(FunctionCallingModeTag::Any)
          in .specific?
            new(FunctionCallingModeTag::Any, value.function_names)
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "mode", @mode.to_s.upcase
            if names = @allowed_function_names
              json.field "allowedFunctionNames", names
            end
          end
        end
      end

      struct ToolConfig
        include JSON::Serializable

        @[JSON::Field(key: "functionCallingConfig")]
        getter function_calling_config : FunctionCallingMode?

        def initialize(@function_calling_config : FunctionCallingMode? = nil)
        end
      end

      struct GenerationConfig
        include JSON::Serializable

        @[JSON::Field(key: "stopSequences")]
        property stop_sequences : Array(String)?
        @[JSON::Field(key: "temperature")]
        property temperature : Float64?
        @[JSON::Field(key: "candidateCount")]
        property candidate_count : Int32?
        @[JSON::Field(key: "maxOutputTokens")]
        property max_output_tokens : Int64?
        @[JSON::Field(key: "topP")]
        property top_p : Float64?
        @[JSON::Field(key: "topK")]
        property top_k : Int32?
        @[JSON::Field(key: "presencePenalty")]
        property presence_penalty : Float64?
        @[JSON::Field(key: "frequencyPenalty")]
        property frequency_penalty : Float64?
        @[JSON::Field(key: "responseMimeType")]
        property response_mime_type : String?
        @[JSON::Field(key: "responseSchema")]
        property response_schema : Schema?
        @[JSON::Field(key: "_responseJsonSchema")]
        property internal_response_json_schema : JSON::Any?
        @[JSON::Field(key: "responseJsonSchema")]
        property response_json_schema : JSON::Any?
        @[JSON::Field(key: "responseLogprobs")]
        property response_logprobs : Bool?
        @[JSON::Field(key: "logprobs")]
        property logprobs : Int32?
        @[JSON::Field(key: "thinkingConfig")]
        property thinking_config : ThinkingConfig?
        # Modalities requested from models that produce more than text.
        @[JSON::Field(key: "responseModalities")]
        property response_modalities : Array(ResponseModality)?
        @[JSON::Field(key: "imageConfig")]
        property image_config : ImageConfig?

        def initialize(
          @stop_sequences : Array(String)? = nil,
          @temperature : Float64? = nil,
          @candidate_count : Int32? = nil,
          @max_output_tokens : Int64? = nil,
          @top_p : Float64? = nil,
          @top_k : Int32? = nil,
          @presence_penalty : Float64? = nil,
          @frequency_penalty : Float64? = nil,
          @response_mime_type : String? = nil,
          @response_schema : Schema? = nil,
          @internal_response_json_schema : JSON::Any? = nil,
          @response_json_schema : JSON::Any? = nil,
          @response_logprobs : Bool? = nil,
          @logprobs : Int32? = nil,
          @thinking_config : ThinkingConfig? = nil,
          @response_modalities : Array(ResponseModality)? = nil,
          @image_config : ImageConfig? = nil,
        )
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def empty? : Bool
          @stop_sequences.nil? && @temperature.nil? && @candidate_count.nil? && @max_output_tokens.nil? &&
            @top_p.nil? && @top_k.nil? && @presence_penalty.nil? && @frequency_penalty.nil? &&
            @response_mime_type.nil? && @response_schema.nil? && @internal_response_json_schema.nil? &&
            @response_json_schema.nil? && @response_logprobs.nil? && @logprobs.nil? &&
            @thinking_config.nil? && @response_modalities.nil? && @image_config.nil?
        end
        # ameba:enable Metrics/CyclomaticComplexity
      end

      # Response modalities supported by Gemini's multimodal-output models
      # (upstream `completion::ResponseModality`).
      enum ResponseModality
        Text
        Image
        Audio

        def to_wire : String
          case self
          in .text?  then "TEXT"
          in .image? then "IMAGE"
          in .audio? then "AUDIO"
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_wire)
        end

        def self.parse(value : String) : self
          case value
          when "TEXT"  then Text
          when "IMAGE" then Image
          when "AUDIO" then Audio
          else              raise Crig::ProviderError.response("Unknown Gemini response modality: #{value}")
          end
        end

        def self.new(pull : JSON::PullParser)
          parse(pull.read_string)
        end
      end

      struct AdditionalParameters
        getter generation_config : GenerationConfig?
        getter additional_params : JSON::Any?

        def initialize(@generation_config : GenerationConfig? = nil, @additional_params : JSON::Any? = nil)
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          generation_config = hash["generationConfig"]?.try { |entry| GenerationConfig.from_json(entry.to_json) }
          additional_hash = hash.reject { |key, _| key == "generationConfig" }
          additional_params = additional_hash.empty? ? nil : JSON.parse(additional_hash.to_json)
          new(generation_config, additional_params)
        end

        def with_config(cfg : GenerationConfig) : self
          self.class.new(cfg, @additional_params)
        end

        def with_params(params : JSON::Any) : self
          self.class.new(@generation_config, params)
        end
      end

      # Both spellings Gemini accepts for `cachedContent`.
      CACHED_CONTENT = ["cachedContent", "cached_content"]
      # Both spellings a caller can smuggle the conflicting fields under.
      SYSTEM_INSTRUCTION = ["systemInstruction", "system_instruction"]
      TOOLS              = ["tools"]
      TOOL_CONFIG        = ["toolConfig", "tool_config"]

      struct GenerateContentRequest
        getter contents : Array(Content)
        getter tools : Array(Tool)?
        getter tool_config : ToolConfig?
        getter generation_config : GenerationConfig?
        getter system_instruction : Content?
        getter additional_params : JSON::Any?
        getter cached_content : String?

        def initialize(
          @contents : Array(Content),
          @tools : Array(Tool)? = nil,
          @tool_config : ToolConfig? = nil,
          @generation_config : GenerationConfig? = nil,
          @system_instruction : Content? = nil,
          @additional_params : JSON::Any? = nil,
          @cached_content : String? = nil,
        )
        end

        # Set an explicit cache handle, requiring the `cachedContents/` prefix.
        # Rejects a different existing handle, or system instructions, tools, or
        # tool configuration in typed or additional fields — the cache owns all
        # three, and Gemini's 400 does not say which conflicted (upstream
        # #2375).
        # ameba:disable Metrics/CyclomaticComplexity
        def with_cached_content(name : String) : Nil
          unless name.starts_with?("cachedContents/")
            raise Crig::EncodeError.request(
              "gemini cached content handle should look like `cachedContents/<id>`, got `#{name}`")
          end

          if (existing = @cached_content) && existing != name
            raise Crig::EncodeError.request(
              "a Gemini request set cached content twice, to `#{existing}` and `#{name}` — set it one way or the other")
          end

          conflicts = [] of String
          conflicts << "a system instruction (preamble)" if @system_instruction || smuggled_additional(SYSTEM_INSTRUCTION)
          smuggled_tools = smuggled_additional(TOOLS)
          conflicts << "tools" if @tools || smuggled_tools
          conflicts << "a tool choice" if @tool_config || smuggled_additional(TOOL_CONFIG)

          unless conflicts.empty?
            has_declarations = (@tools || [] of Tool).any? { |tool| !tool.function_declarations.empty? }
            if tools_value = smuggled_tools.try(&.as_a?)
              has_declarations ||= tools_value.any? do |tool|
                tool.as_h?.try do |fields|
                  ["functionDeclarations", "function_declarations"].any? do |spelling|
                    fields[spelling]?.try(&.as_a?).try { |declarations| !declarations.empty? } || false
                  end
                end || false
              end
            end
            caveat = if has_declarations
                       " Note that function declarations in a cache are declarations only — rig's " \
                       "`Agent` can only dispatch tools it advertised, so a cached function tool set is " \
                       "never executable from an agent; it is usable only when you drive " \
                       "`GenerateContent` yourself and run the tool loop. (Provider-hosted tools such " \
                       "as `codeExecution` run on Gemini's side and are fine to keep in the cache.)"
                     else
                       ""
                     end
            raise Crig::EncodeError.request(
              "a Gemini request using cached content `#{name}` also set #{conflicts.join(" and ")}. " \
              "The cached content already owns the system instruction, tools and tool choice for every " \
              "request that uses it — move them into the cache, or drop the cache handle.#{caveat}")
          end

          @cached_content = name
        end

        private def smuggled_additional(spellings : Array(String)) : JSON::Any?
          blob = @additional_params.try(&.as_h?)
          return unless blob

          spellings.each do |key|
            if value = blob[key]?
              return value
            end
          end
          nil
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "contents", @contents
            if tools = @tools
              json.field "tools", tools
            end
            if tool_config = @tool_config
              json.field "toolConfig", tool_config
            end
            if generation_config = @generation_config
              json.field "generationConfig", generation_config
            end
            if system_instruction = @system_instruction
              json.field "systemInstruction", system_instruction
            end
            if cached_content = @cached_content
              json.field "cachedContent", cached_content
            end
            if additional_params = @additional_params
              additional_params.as_h.each do |key, value|
                next if CACHED_CONTENT.includes?(key)

                json.field key do
                  value.to_json(json)
                end
              end
            end
          end
        end
      end

      struct FinishReason
        enum Kind
          FinishReasonUnspecified
          Stop
          MaxTokens
          Safety
          Recitation
          Language
          Other
          Blocklist
          ProhibitedContent
          Spii
          MalformedFunctionCall
          UnexpectedToolCall
          MissingThoughtSignature
          TooManyToolCalls
          MalformedResponse
          Unknown
        end

        getter kind : Kind
        getter raw : String?

        FinishReasonUnspecified = new(Kind::FinishReasonUnspecified)
        Stop                    = new(Kind::Stop)
        MaxTokens               = new(Kind::MaxTokens)
        Safety                  = new(Kind::Safety)
        Recitation              = new(Kind::Recitation)
        Language                = new(Kind::Language)
        Other                   = new(Kind::Other)
        Blocklist               = new(Kind::Blocklist)
        ProhibitedContent       = new(Kind::ProhibitedContent)
        Spii                    = new(Kind::Spii)
        MalformedFunctionCall   = new(Kind::MalformedFunctionCall)
        UnexpectedToolCall      = new(Kind::UnexpectedToolCall)
        MissingThoughtSignature = new(Kind::MissingThoughtSignature)
        TooManyToolCalls        = new(Kind::TooManyToolCalls)
        MalformedResponse       = new(Kind::MalformedResponse)

        def initialize(@kind : Kind, @raw : String? = nil)
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def self.parse(value : String) : self
          case value
          when "FINISH_REASON_UNSPECIFIED" then FinishReasonUnspecified
          when "STOP"                      then Stop
          when "MAX_TOKENS"                then MaxTokens
          when "SAFETY"                    then Safety
          when "RECITATION"                then Recitation
          when "LANGUAGE"                  then Language
          when "OTHER"                     then Other
          when "BLOCKLIST"                 then Blocklist
          when "PROHIBITED_CONTENT"        then ProhibitedContent
          when "SPII"                      then Spii
          when "MALFORMED_FUNCTION_CALL"   then MalformedFunctionCall
          when "UNEXPECTED_TOOL_CALL"      then UnexpectedToolCall
          when "MISSING_THOUGHT_SIGNATURE" then MissingThoughtSignature
          when "TOO_MANY_TOOL_CALLS"       then TooManyToolCalls
          when "MALFORMED_RESPONSE"        then MalformedResponse
          else                                  new(Kind::Unknown, value)
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        def self.new(pull : JSON::PullParser) : self
          parse(pull.read_string)
        end

        def finish_reason_unspecified? : Bool
          @kind.finish_reason_unspecified?
        end

        def stop? : Bool
          @kind.stop?
        end

        def max_tokens? : Bool
          @kind.max_tokens?
        end

        def safety? : Bool
          @kind.safety?
        end

        def recitation? : Bool
          @kind.recitation?
        end

        def language? : Bool
          @kind.language?
        end

        def other? : Bool
          @kind.other?
        end

        def blocklist? : Bool
          @kind.blocklist?
        end

        def prohibited_content? : Bool
          @kind.prohibited_content?
        end

        def spii? : Bool
          @kind.spii?
        end

        def malformed_function_call? : Bool
          @kind.malformed_function_call?
        end

        def unexpected_tool_call? : Bool
          @kind.unexpected_tool_call?
        end

        def missing_thought_signature? : Bool
          @kind.missing_thought_signature?
        end

        def too_many_tool_calls? : Bool
          @kind.too_many_tool_calls?
        end

        def malformed_response? : Bool
          @kind.malformed_response?
        end

        def unknown? : Bool
          @kind.unknown?
        end

        def to_wire : String
          case @kind
          in .finish_reason_unspecified? then "FINISH_REASON_UNSPECIFIED"
          in .stop?                      then "STOP"
          in .max_tokens?                then "MAX_TOKENS"
          in .safety?                    then "SAFETY"
          in .recitation?                then "RECITATION"
          in .language?                  then "LANGUAGE"
          in .other?                     then "OTHER"
          in .blocklist?                 then "BLOCKLIST"
          in .prohibited_content?        then "PROHIBITED_CONTENT"
          in .spii?                      then "SPII"
          in .malformed_function_call?   then "MALFORMED_FUNCTION_CALL"
          in .unexpected_tool_call?      then "UNEXPECTED_TOOL_CALL"
          in .missing_thought_signature? then "MISSING_THOUGHT_SIGNATURE"
          in .too_many_tool_calls?       then "TOO_MANY_TOOL_CALLS"
          in .malformed_response?        then "MALFORMED_RESPONSE"
          in .unknown?                   then @raw || "UNKNOWN"
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_wire)
        end

        def to_s(io : IO) : Nil
          io << to_wire
        end
      end

      def self.normalize_finish_reason(reason : FinishReason?) : Crig::Completion::FinishReason?
        return unless reason

        return if reason.finish_reason_unspecified?
        return Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop) if reason.stop?
        return Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length) if reason.max_tokens?
        if reason.safety? || reason.blocklist? || reason.prohibited_content? || reason.spii?
          return Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)
        end

        Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason.to_wire)
      end

      # A rated harm probability. A value this build does not know is carried
      # verbatim rather than rejecting the rating — and with it the reply — that
      # states it (upstream `HarmProbability::Unknown`).
      struct HarmProbability
        enum Kind
          HarmProbabilityUnspecified
          Negligible
          Low
          Medium
          High
          Unknown
        end

        getter kind : Kind
        getter raw : String?

        HarmProbabilityUnspecified = new(Kind::HarmProbabilityUnspecified)
        Negligible                 = new(Kind::Negligible)
        Low                        = new(Kind::Low)
        Medium                     = new(Kind::Medium)
        High                       = new(Kind::High)

        def initialize(@kind : Kind, @raw : String? = nil)
        end

        def self.parse(value : String) : self
          case value
          when "HARM_PROBABILITY_UNSPECIFIED" then HarmProbabilityUnspecified
          when "NEGLIGIBLE"                   then Negligible
          when "LOW"                          then Low
          when "MEDIUM"                       then Medium
          when "HIGH"                         then High
          else                                     new(Kind::Unknown, value)
          end
        end

        def self.new(pull : JSON::PullParser) : self
          parse(pull.read_string)
        end

        def unknown? : Bool
          @kind.unknown?
        end

        def to_wire : String
          case @kind
          in .harm_probability_unspecified? then "HARM_PROBABILITY_UNSPECIFIED"
          in .negligible?                   then "NEGLIGIBLE"
          in .low?                          then "LOW"
          in .medium?                       then "MEDIUM"
          in .high?                         then "HIGH"
          in .unknown?                      then @raw || "UNKNOWN"
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_wire)
        end

        def to_s(io : IO) : Nil
          io << to_wire
        end
      end

      # A rated harm category, with the same verbatim carry of a value this
      # build does not know (upstream `HarmCategory::Unknown`): Google adds
      # categories without notice, and the block chunk that names one still has
      # to describe the block.
      struct HarmCategory
        enum Kind
          HarmCategoryUnspecified
          HarmCategoryDerogatory
          HarmCategoryToxicity
          HarmCategoryViolence
          HarmCategorySexually
          HarmCategoryMedical
          HarmCategoryDangerous
          HarmCategoryHarassment
          HarmCategoryHateSpeech
          HarmCategorySexuallyExplicit
          HarmCategoryDangerousContent
          HarmCategoryCivicIntegrity
          # Request-only: a category the API's safety filters take but its
          # ratings do not report (upstream's extension names it for requests).
          HarmCategoryJailbreak
          Unknown
        end

        getter kind : Kind
        getter raw : String?

        HarmCategoryUnspecified      = new(Kind::HarmCategoryUnspecified)
        HarmCategoryDerogatory       = new(Kind::HarmCategoryDerogatory)
        HarmCategoryToxicity         = new(Kind::HarmCategoryToxicity)
        HarmCategoryViolence         = new(Kind::HarmCategoryViolence)
        HarmCategorySexually         = new(Kind::HarmCategorySexually)
        HarmCategoryMedical          = new(Kind::HarmCategoryMedical)
        HarmCategoryDangerous        = new(Kind::HarmCategoryDangerous)
        HarmCategoryHarassment       = new(Kind::HarmCategoryHarassment)
        HarmCategoryHateSpeech       = new(Kind::HarmCategoryHateSpeech)
        HarmCategorySexuallyExplicit = new(Kind::HarmCategorySexuallyExplicit)
        HarmCategoryDangerousContent = new(Kind::HarmCategoryDangerousContent)
        HarmCategoryCivicIntegrity   = new(Kind::HarmCategoryCivicIntegrity)
        HarmCategoryJailbreak        = new(Kind::HarmCategoryJailbreak)

        def initialize(@kind : Kind, @raw : String? = nil)
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def self.parse(value : String) : self
          case value
          when "HARM_CATEGORY_UNSPECIFIED"       then HarmCategoryUnspecified
          when "HARM_CATEGORY_DEROGATORY"        then HarmCategoryDerogatory
          when "HARM_CATEGORY_TOXICITY"          then HarmCategoryToxicity
          when "HARM_CATEGORY_VIOLENCE"          then HarmCategoryViolence
          when "HARM_CATEGORY_SEXUALLY"          then HarmCategorySexually
          when "HARM_CATEGORY_MEDICAL"           then HarmCategoryMedical
          when "HARM_CATEGORY_DANGEROUS"         then HarmCategoryDangerous
          when "HARM_CATEGORY_HARASSMENT"        then HarmCategoryHarassment
          when "HARM_CATEGORY_HATE_SPEECH"       then HarmCategoryHateSpeech
          when "HARM_CATEGORY_SEXUALLY_EXPLICIT" then HarmCategorySexuallyExplicit
          when "HARM_CATEGORY_DANGEROUS_CONTENT" then HarmCategoryDangerousContent
          when "HARM_CATEGORY_CIVIC_INTEGRITY"   then HarmCategoryCivicIntegrity
          when "HARM_CATEGORY_JAILBREAK"         then HarmCategoryJailbreak
          else                                        new(Kind::Unknown, value)
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        def self.new(pull : JSON::PullParser) : self
          parse(pull.read_string)
        end

        def unknown? : Bool
          @kind.unknown?
        end

        def to_wire : String
          case @kind
          in .harm_category_unspecified?       then "HARM_CATEGORY_UNSPECIFIED"
          in .harm_category_derogatory?        then "HARM_CATEGORY_DEROGATORY"
          in .harm_category_toxicity?          then "HARM_CATEGORY_TOXICITY"
          in .harm_category_violence?          then "HARM_CATEGORY_VIOLENCE"
          in .harm_category_sexually?          then "HARM_CATEGORY_SEXUALLY"
          in .harm_category_medical?           then "HARM_CATEGORY_MEDICAL"
          in .harm_category_dangerous?         then "HARM_CATEGORY_DANGEROUS"
          in .harm_category_harassment?        then "HARM_CATEGORY_HARASSMENT"
          in .harm_category_hate_speech?       then "HARM_CATEGORY_HATE_SPEECH"
          in .harm_category_sexually_explicit? then "HARM_CATEGORY_SEXUALLY_EXPLICIT"
          in .harm_category_dangerous_content? then "HARM_CATEGORY_DANGEROUS_CONTENT"
          in .harm_category_civic_integrity?   then "HARM_CATEGORY_CIVIC_INTEGRITY"
          in .harm_category_jailbreak?         then "HARM_CATEGORY_JAILBREAK"
          in .unknown?                         then @raw || "UNKNOWN"
          end
        end

        # The Interactions spelling of the category, such as `hate_speech`
        # (upstream's `HarmCategory::interactions`). A category the Interactions
        # API does not name has none, which the writer reports.
        def to_interactions_wire : String
          case @kind
          in .harm_category_harassment?        then "harassment"
          in .harm_category_hate_speech?       then "hate_speech"
          in .harm_category_sexually_explicit? then "sexually_explicit"
          in .harm_category_dangerous_content? then "dangerous_content"
          in .harm_category_civic_integrity?   then "civic_integrity"
          in .harm_category_jailbreak?         then "jailbreak"
          in .harm_category_unspecified?, .harm_category_derogatory?, .harm_category_toxicity?,
             .harm_category_violence?, .harm_category_sexually?, .harm_category_medical?,
             .harm_category_dangerous?, .unknown?
            raise Crig::EncodeError.request(
              "Gemini interactions safety settings name only harassment, hate_speech, " \
              "sexually_explicit, dangerous_content, civic_integrity and jailbreak; " \
              "`#{to_wire}` has no Interactions spelling")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_wire)
        end

        def to_s(io : IO) : Nil
          io << to_wire
        end
      end

      struct SafetyRating
        include JSON::Serializable

        getter category : HarmCategory
        getter probability : HarmProbability

        def initialize(@category : HarmCategory, @probability : HarmProbability)
        end
      end

      struct CitationSource
        include JSON::Serializable

        @[JSON::Field(key: "uri")]
        getter uri : String?
        @[JSON::Field(key: "startIndex")]
        getter start_index : Int32?
        @[JSON::Field(key: "endIndex")]
        getter end_index : Int32?
        getter license : String?

        def initialize(@uri : String? = nil, @start_index : Int32? = nil, @end_index : Int32? = nil, @license : String? = nil)
        end
      end

      struct CitationMetadata
        include JSON::Serializable

        @[JSON::Field(key: "citationSources")]
        getter citation_sources : Array(CitationSource) = [] of CitationSource

        def initialize(@citation_sources : Array(CitationSource) = [] of CitationSource)
        end
      end

      struct LogProbCandidate
        include JSON::Serializable

        getter token : String?
        @[JSON::Field(key: "tokenId")]
        getter token_id : Int32?
        @[JSON::Field(key: "logProbability")]
        getter log_probability : Float64?

        def initialize(@token : String? = nil, @token_id : Int32? = nil, @log_probability : Float64? = nil)
        end
      end

      struct TopCandidate
        include JSON::Serializable

        getter candidates : Array(LogProbCandidate) = [] of LogProbCandidate

        def initialize(@candidates : Array(LogProbCandidate) = [] of LogProbCandidate)
        end
      end

      struct LogprobsResult
        include JSON::Serializable

        @[JSON::Field(key: "topCandidates")]
        getter top_candidates : Array(TopCandidate) = [] of TopCandidate
        @[JSON::Field(key: "logProbabilitySum")]
        getter log_probability_sum : Float64?
        @[JSON::Field(key: "chosenCandidates")]
        getter chosen_candidates : Array(LogProbCandidate) = [] of LogProbCandidate

        def initialize(
          @top_candidates : Array(TopCandidate) = [] of TopCandidate,
          @log_probability_sum : Float64? = nil,
          @chosen_candidates : Array(LogProbCandidate) = [] of LogProbCandidate,
        )
        end
      end

      struct BlockReason
        enum Kind
          BlockReasonUnspecified
          Safety
          Other
          Blocklist
          ProhibitedContent
          Unknown
        end

        getter kind : Kind
        getter raw : String?

        BlockReasonUnspecified = new(Kind::BlockReasonUnspecified)
        Safety                 = new(Kind::Safety)
        Other                  = new(Kind::Other)
        Blocklist              = new(Kind::Blocklist)
        ProhibitedContent      = new(Kind::ProhibitedContent)

        def initialize(@kind : Kind, @raw : String? = nil)
        end

        def self.parse(value : String) : self
          case value
          when "BLOCK_REASON_UNSPECIFIED" then BlockReasonUnspecified
          when "SAFETY"                   then Safety
          when "OTHER"                    then Other
          when "BLOCKLIST"                then Blocklist
          when "PROHIBITED_CONTENT"       then ProhibitedContent
          else                                 new(Kind::Unknown, value)
          end
        end

        def self.new(pull : JSON::PullParser) : self
          parse(pull.read_string)
        end

        def unknown? : Bool
          @kind.unknown?
        end

        def to_wire : String
          case @kind
          in .block_reason_unspecified? then "BLOCK_REASON_UNSPECIFIED"
          in .safety?                   then "SAFETY"
          in .other?                    then "OTHER"
          in .blocklist?                then "BLOCKLIST"
          in .prohibited_content?       then "PROHIBITED_CONTENT"
          in .unknown?                  then @raw || "UNKNOWN"
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_wire)
        end

        def to_s(io : IO) : Nil
          io << to_wire
        end
      end

      struct PromptFeedback
        include JSON::Serializable

        @[JSON::Field(key: "blockReason")]
        getter block_reason : BlockReason?
        @[JSON::Field(key: "safetyRatings")]
        getter safety_ratings : Array(SafetyRating)?

        def initialize(@block_reason : BlockReason? = nil, @safety_ratings : Array(SafetyRating)? = nil)
        end

        # The ratings a block is explained by, formatted for the refusal's
        # message (upstream's `, safety_ratings=[CATEGORY=PROBABILITY, …]`), or
        # nothing when the feedback carries none.
        def ratings_summary : String
          ratings = @safety_ratings
          return "" if ratings.nil? || ratings.empty?

          entries = ratings.map { |rating| "#{rating.category.to_wire}=#{rating.probability.to_wire}" }
          ", safety_ratings=[#{entries.join(", ")}]"
        end
      end

      struct UsageMetadata
        include JSON::Serializable

        @[JSON::Field(key: "promptTokenCount")]
        getter prompt_token_count : Int32 = 0
        @[JSON::Field(key: "cachedContentTokenCount")]
        getter cached_content_token_count : Int32?
        @[JSON::Field(key: "candidatesTokenCount")]
        getter candidates_token_count : Int32?
        @[JSON::Field(key: "totalTokenCount")]
        getter total_token_count : Int32 = 0
        @[JSON::Field(key: "thoughtsTokenCount")]
        getter thoughts_token_count : Int32?
        @[JSON::Field(key: "toolUsePromptTokenCount")]
        getter tool_use_prompt_token_count : Int32?

        def initialize(
          @prompt_token_count : Int32,
          @cached_content_token_count : Int32? = nil,
          @candidates_token_count : Int32? = nil,
          @total_token_count : Int32 = 0,
          @thoughts_token_count : Int32? = nil,
          @tool_use_prompt_token_count : Int32? = nil,
        )
        end

        # One meaning for every provider: input is the prompt plus the
        # hosted-tool prompt, output is the candidates plus the thoughts, and
        # the total is their sum (upstream #2631). A counter the metadata did
        # not carry stays unknown: only the counts Gemini sent are reported.
        def token_usage : Crig::Completion::Usage
          tool_use = @tool_use_prompt_token_count.try(&.to_i64)
          thoughts = @thoughts_token_count.try(&.to_i64)
          input_tokens = @prompt_token_count.to_i64 + (tool_use || 0_i64)
          output_tokens = (@candidates_token_count.try(&.to_i64) || 0_i64) + (thoughts || 0_i64)
          Crig::Completion::Usage.new(
            input_tokens: input_tokens,
            output_tokens: output_tokens,
            total_tokens: input_tokens + output_tokens,
            cached_input_tokens: @cached_content_token_count.try(&.to_i64),
            reasoning_tokens: thoughts,
            tool_use_prompt_tokens: tool_use,
          )
        end
      end

      struct ModalityTokenCount
        include JSON::Serializable

        @[JSON::Field(key: "modality")]
        getter modality : Modality
        @[JSON::Field(key: "tokenCount")]
        getter token_count : Int32 = 0

        def initialize(@modality : Modality, @token_count : Int32 = 0)
        end
      end

      enum Modality
        MODALITY_UNSPECIFIED
        TEXT
        IMAGE
        VIDEO
        AUDIO
        DOCUMENT
      end

      enum TrafficType
        TRAFFIC_TYPE_UNSPECIFIED
        ON_DEMAND
        PROVISIONED_THROUGHPUT
      end

      struct ContentCandidate
        include JSON::Serializable

        getter content : Content?
        @[JSON::Field(key: "finishReason")]
        getter finish_reason : FinishReason?
        @[JSON::Field(key: "safetyRatings")]
        getter safety_ratings : Array(SafetyRating)?
        @[JSON::Field(key: "citationMetadata")]
        getter citation_metadata : CitationMetadata?
        @[JSON::Field(key: "tokenCount")]
        getter token_count : Int32?
        @[JSON::Field(key: "avgLogprobs")]
        getter avg_logprobs : Float64?
        @[JSON::Field(key: "logprobsResult")]
        getter logprobs_result : LogprobsResult?
        getter index : Int32?
        @[JSON::Field(key: "finishMessage")]
        getter finish_message : String?

        def initialize(
          @content : Content? = nil,
          @finish_reason : FinishReason? = nil,
          @safety_ratings : Array(SafetyRating)? = nil,
          @citation_metadata : CitationMetadata? = nil,
          @token_count : Int32? = nil,
          @avg_logprobs : Float64? = nil,
          @logprobs_result : LogprobsResult? = nil,
          @index : Int32? = nil,
          @finish_message : String? = nil,
        )
        end
      end

      struct ThinkingConfig
        include JSON::Serializable

        @[JSON::Field(key: "thinkingBudget")]
        getter thinking_budget : Int32
        @[JSON::Field(key: "includeThoughts")]
        getter include_thoughts : Bool?

        def initialize(@thinking_budget : Int32, @include_thoughts : Bool? = nil)
        end
      end

      struct ImageConfig
        include JSON::Serializable

        @[JSON::Field(key: "aspectRatio")]
        getter aspect_ratio : String?
        @[JSON::Field(key: "imageSize")]
        getter image_size : String?

        def initialize(@aspect_ratio : String? = nil, @image_size : String? = nil)
        end

        # `aspectRatio`, such as `"16:9"`.
        def aspect_ratio(aspect_ratio : String) : self
          self.class.new(aspect_ratio, @image_size)
        end

        # `imageSize`, such as `"2K"`.
        def image_size(image_size : String) : self
          self.class.new(@aspect_ratio, image_size)
        end
      end

      struct CodeExecution
        include JSON::Serializable
      end

      enum HarmBlockThreshold
        HarmBlockThresholdUnspecified
        BlockLowAndAbove
        BlockMediumAndAbove
        BlockOnlyHigh
        BlockNone
        Off

        def self.parse(value : String) : self
          case value
          when "HARM_BLOCK_THRESHOLD_UNSPECIFIED" then HarmBlockThresholdUnspecified
          when "BLOCK_LOW_AND_ABOVE"              then BlockLowAndAbove
          when "BLOCK_MEDIUM_AND_ABOVE"           then BlockMediumAndAbove
          when "BLOCK_ONLY_HIGH"                  then BlockOnlyHigh
          when "BLOCK_NONE"                       then BlockNone
          when "OFF"                              then Off
          else
            raise Crig::ProviderError.response("Unknown Gemini harm block threshold: #{value}")
          end
        end

        def self.new(pull : JSON::PullParser)
          parse(pull.read_string)
        end

        # The GenerateContent spelling, such as `BLOCK_ONLY_HIGH`.
        def to_wire : String
          case self
          in .harm_block_threshold_unspecified? then "HARM_BLOCK_THRESHOLD_UNSPECIFIED"
          in .block_low_and_above?              then "BLOCK_LOW_AND_ABOVE"
          in .block_medium_and_above?           then "BLOCK_MEDIUM_AND_ABOVE"
          in .block_only_high?                  then "BLOCK_ONLY_HIGH"
          in .block_none?                       then "BLOCK_NONE"
          in .off?                              then "OFF"
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(to_wire)
        end

        # The Interactions spelling, such as `block_only_high` (upstream's
        # `HarmBlockThreshold::interactions`). The unspecified default has none.
        def to_interactions_wire : String
          case self
          in .block_low_and_above?    then "block_low_and_above"
          in .block_medium_and_above? then "block_medium_and_above"
          in .block_only_high?        then "block_only_high"
          in .block_none?             then "block_none"
          in .off?                    then "off"
          in .harm_block_threshold_unspecified?
            raise Crig::EncodeError.request(
              "a Gemini interactions safety setting needs a threshold; " \
              "`HARM_BLOCK_THRESHOLD_UNSPECIFIED` has no Interactions spelling")
          end
        end
      end

      struct SafetySetting
        include JSON::Serializable

        getter category : HarmCategory
        getter threshold : HarmBlockThreshold

        def initialize(@category : HarmCategory, @threshold : HarmBlockThreshold)
        end
      end

      struct GenerateContentResponse
        include JSON::Serializable

        @[JSON::Field(key: "responseId")]
        getter response_id : String = ""
        getter candidates : Array(ContentCandidate) = [] of ContentCandidate
        @[JSON::Field(key: "promptFeedback")]
        getter prompt_feedback : PromptFeedback?
        @[JSON::Field(key: "usageMetadata")]
        getter usage_metadata : UsageMetadata?
        @[JSON::Field(key: "modelVersion")]
        getter model_version : String?
        # The service's in-band abort, when it sent one instead of a reply.
        getter error : JSON::Any?

        def initialize(
          @response_id : String = "",
          @candidates : Array(ContentCandidate) = [] of ContentCandidate,
          @prompt_feedback : PromptFeedback? = nil,
          @usage_metadata : UsageMetadata? = nil,
          @model_version : String? = nil,
          @error : JSON::Any? = nil,
        )
        end

        def self.tool_protocol_error?(finish_reason : FinishReason?, finish_message : String?) : Crig::ProviderError?
          return unless finish_reason

          if finish_reason.malformed_function_call? || finish_reason.unexpected_tool_call? || finish_reason.missing_thought_signature? || finish_reason.too_many_tool_calls? || finish_reason.malformed_response?
            message = finish_message || "no finish message provided"
            Crig::ProviderError.response("Gemini stopped with finish_reason=#{finish_reason}: #{message}")
          end
        end

        # `PROHIBITED_CONTENT`, `SAFETY` and `BLOCKLIST` judge the prompt's
        # content: a final refusal. `OTHER` is Google's "blocked due to
        # unknown reasons" — the same prompt is answered on the next call — and
        # a reason this version does not know is by definition unknown too, so
        # both travel as a retryable provider response carrying the reason as
        # the code. `BLOCK_REASON_UNSPECIFIED` names no block (upstream #2500).
        # The safety ratings travel in the message, so the refusal says which
        # rating decided it.
        def self.blocked_prompt_error(feedback : PromptFeedback) : Crig::ProviderError?
          block_reason = feedback.block_reason
          return unless block_reason
          return if block_reason.kind.block_reason_unspecified?

          reason = block_reason.to_wire
          message = "Gemini blocked the prompt: block_reason=#{reason}#{feedback.ratings_summary}"
          response = case block_reason.kind
                     in .safety?, .blocklist?, .prohibited_content?
                       Crig::ProviderResponseError.without_status(message).with_code(reason).with_refusal(true)
                     in .other?, .unknown?
                       Crig::ProviderResponseError.without_status(message).with_code(reason).with_transient(true)
                     in .block_reason_unspecified?
                       return
                     end
          Crig::ProviderError.preserved(response)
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

        def create_request_body(request : Crig::Completion::Request::CompletionRequest) : GenerateContentRequest
          Gemini.create_request_body(request)
        end

        # A request the adapter cannot build is reported as the request failure
        # it is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        def build_request(request : Crig::Completion::Request::CompletionRequest) : GenerateContentRequest
          Gemini.create_request_body(request)
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        # One unary reply, through the GenerateContent wire (upstream
        # `Model<GenerateContent, T>`): the wire builds the body, addresses the
        # endpoint and decodes the reply, and the driver folds it.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          wire_model.call(request)
        end

        # One streamed reply, through the same wire and the same decoder, so a
        # turn's unary and streamed shapes normalize identically.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        # The wire bound to a transport rooted at this client's API root.
        private def wire_model
          Crig::Driver::Model.new(
            Wire::GenerateContent.new(@client.config, @model),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end
      end

      def self.create_request_body(completion_request : Crig::Completion::Request::CompletionRequest) : GenerateContentRequest
        # Only reasoning this dialect issued is replayed here.
        completion_request = completion_request.replayable_to([Crig::Completion::Issuer.new(ISSUER)])
        full_history = [] of Crig::Completion::Message
        if documents_message = completion_request.normalized_documents
          full_history << documents_message
        end
        full_history.concat(completion_request.chat_history.to_a)

        # A system turn is an instruction, not content: it joins the
        # `systemInstruction` ahead of the history (upstream
        # `split_system_messages_from_history`).
        history = [] of Crig::Completion::Message
        system_turns = [] of String
        full_history.each do |message|
          if message.role.system?
            text = message.rag_text
            system_turns << text if text
          else
            history << message
          end
        end

        additional_params_json = completion_request.additional_params || JSON.parse("{}")
        params = AdditionalParameters.from_json_value(additional_params_json)
        generation_config = params.generation_config

        if schema = completion_request.output_schema
          generation_config ||= GenerationConfig.new
          generation_config.response_mime_type = "application/json"
          generation_config.response_json_schema = schema
        end

        if generation_config
          generation_config.temperature = completion_request.temperature if completion_request.temperature
          generation_config.max_output_tokens = completion_request.max_tokens if completion_request.max_tokens
        end

        instruction = system_turns.empty? ? completion_request.preamble : system_turns.join("\n\n")
        system_instruction = instruction.try do |text|
          Content.new([Part.text(text)], role: Role::Model)
        end

        tools = completion_request.tools.empty? ? nil : [Tool.from_tool_definitions(completion_request.tools)]
        tool_config = completion_request.tool_choice.try do |choice|
          ToolConfig.new(FunctionCallingMode.from_tool_choice(choice))
        end

        GenerateContentRequest.new(
          history.map { |message| Content.from_message(message) },
          tools: tools,
          tool_config: tool_config,
          generation_config: generation_config,
          system_instruction: system_instruction,
          additional_params: params.additional_params,
        )
      end

      def self.resolve_request_model(default_model : String, completion_request : Crig::Completion::Request::CompletionRequest) : String
        completion_request.model || default_model
      end

      # Remove thought signatures from every part before the newest user text
      # content (upstream `drop_finished_signatures`): the turns the model has
      # finished re-send none of them, which keeps Gemini 3 from re-expanding
      # (and re-billing) reasoning it already produced. Only the signature keys
      # go; every other field is unchanged.
      def self.drop_finished_signatures(contents : Array(Content)) : Nil
        current = contents.rindex do |content|
          content.role.try(&.user?) == true &&
            content.parts.any?(&.part.kind.text?) &&
            !content.parts.any?(&.part.kind.function_response?)
        end
        return unless current

        current.times do |content_index|
          content = contents[content_index]
          content.parts.each_with_index do |part, index|
            next if part.thought_signature.nil? && part.additional_params.nil?

            params = part.additional_params
            if object = params.try(&.as_h?)
              object.delete("thoughtSignature")
              object.delete("thought_signature")
            end
            content.parts[index] = Part.new(
              part.part,
              thought: part.thought,
              thought_signature: nil,
              additional_params: params,
            )
          end
        end
      end

      # The wire name of a part kind, for error and warning messages (upstream
      # `part_kind_name`).
      def self.part_kind_name(part : PartKind) : String
        case part.kind
        in .text?                  then "text"
        in .inline_data?           then "inlineData"
        in .function_call?         then "functionCall"
        in .function_response?     then "functionResponse"
        in .file_data?             then "fileData"
        in .executable_code?       then "executableCode"
        in .code_execution_result? then "codeExecutionResult"
        end
      end

      def self.completion_endpoint(model : String) : String
        "/v1beta/models/#{model}:generateContent"
      end

      def self.streaming_endpoint(model : String) : String
        "/v1beta/models/#{model}:streamGenerateContent"
      end

      def self.flatten_schema(schema : JSON::Any) : JSON::Any
        object = schema.as_h?
        return schema unless object

        defs = object["$defs"]? || object["definitions"]?
        return schema unless defs

        defs_object = defs.as_h?
        raise Crig::EncodeError.request("$defs must be an object") unless defs_object

        resolved = resolve_refs(schema, defs_object)
        resolved_object = resolved.as_h?
        if resolved_object
          cleaned = resolved_object.reject { |key, _| key == "$defs" || key == "definitions" }
          JSON.parse(cleaned.to_json)
        else
          resolved
        end
      end

      def self.resolve_refs(value : JSON::Any, defs : Hash(String, JSON::Any)) : JSON::Any
        if object = value.as_h?
          if ref_value = object["$ref"]?
            ref_name = parse_ref_path(ref_value.as_s)
            definition = defs[ref_name]? || raise(Crig::EncodeError.request("Reference not found: #{ref_value.as_s}"))
            return resolve_refs(definition, defs)
          end

          resolved = object.each_with_object({} of String => JSON::Any) do |(key, entry), memo|
            memo[key] = resolve_refs(entry, defs)
          end
          JSON.parse(resolved.to_json)
        elsif array = value.as_a?
          JSON.parse(array.map { |entry| resolve_refs(entry, defs) }.to_json)
        else
          value
        end
      end

      def self.parse_ref_path(ref_str : String) : String
        if fragment = ref_str.lchop?('#')
          return fragment.lchop("/$defs/") if fragment.starts_with?("/$defs/")
          return fragment.lchop("/definitions/") if fragment.starts_with?("/definitions/")
          raise Crig::EncodeError.request("Unsupported reference format: #{ref_str}")
        end

        raise Crig::EncodeError.request("Only fragment references (#/...) are supported: #{ref_str}")
      end

      def self.extract_type(type_value : JSON::Any) : String?
        if value = type_value.as_s?
          value
        elsif values = type_value.as_a?
          values.each do |entry|
            type = entry.as_s?
            return type if type && type != "null"
          end
          values.first?.try(&.as_s?)
        end
      end

      def self.nullable_type?(type_value : JSON::Any?) : Bool
        type_value.try(&.as_a?).try do |types|
          types.any? { |type| type.as_s? == "null" }
        end || false
      end

      def self.extract_type_from_composition(composition : JSON::Any?) : String?
        composition.try(&.as_a?).try do |entries|
          entries.each do |entry|
            object = entry.as_h?
            next unless object
            type_value = object["type"]?
            next unless type_value
            next if type_value.try(&.as_s?) == "null"
            return extract_type(type_value) || (object["properties"]? ? "object" : nil)
          end
          nil
        end
      end

      def self.extract_schema_from_composition(composition : JSON::Any?) : Hash(String, JSON::Any)?
        composition.try(&.as_a?).try do |entries|
          entries.each do |entry|
            object = entry.as_h?
            next unless object
            type_value = object["type"]?
            next unless type_value
            next if type_value.as_s? == "null"
            return object
          end
          nil
        end
      end

      def self.infer_type(object : Hash(String, JSON::Any)) : String
        if type = object["type"]?.try { |value| extract_type(value) }
          return type
        end
        if type = extract_type_from_composition(object["anyOf"]?)
          return type
        end
        if type = extract_type_from_composition(object["oneOf"]?)
          return type
        end
        if type = extract_type_from_composition(object["allOf"]?)
          return type
        end
        return "object" if object["properties"]?
        ""
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Gemini::CompletionModel)
      end
    end
  end
end
