require "./wire/chat/passthrough_tools"
require "http/client"

module Crig
  module Providers
    module OpenAI
      GPT_6_ASTRA                = "gpt-6-astra"
      GPT_6_1_SOL                = "gpt-6.1-sol"
      GPT_6_SOL                  = "gpt-6-sol"
      GPT_6_LUNA                 = "gpt-6-luna"
      GPT_5_4                    = "gpt-5.4"
      GPT_5_4_MINI               = "gpt-5.4-mini"
      GPT_5_4_NANO               = "gpt-5.4-nano"
      GPT_5_2_PRO                = "gpt-5.2-pro"
      GPT_5_2                    = "gpt-5.2"
      GPT_5_1                    = "gpt-5.1"
      GPT_5_6                    = "gpt-5.6"
      GPT_5_6_SOL                = "gpt-5.6-sol"
      GPT_5_6_TERRA              = "gpt-5.6-terra"
      GPT_5_6_LUNA               = "gpt-5.6-luna"
      GPT_5_5                    = "gpt-5.5"
      GPT_5                      = "gpt-5"
      GPT_5_MINI                 = "gpt-5-mini"
      GPT_5_NANO                 = "gpt-5-nano"
      GPT_4_5_PREVIEW            = "gpt-4.5-preview"
      GPT_4_5_PREVIEW_2025_02_27 = "gpt-4.5-preview-2025-02-27"
      GPT_4O_2024_11_20          = "gpt-4o-2024-11-20"
      GPT_4O                     = "gpt-4o"
      GPT_4O_MINI                = "gpt-4o-mini"
      GPT_4O_2024_05_13          = "gpt-4o-2024-05-13"
      GPT_4_TURBO                = "gpt-4-turbo"
      GPT_4_TURBO_2024_04_09     = "gpt-4-turbo-2024-04-09"
      GPT_4_TURBO_PREVIEW        = "gpt-4-turbo-preview"
      GPT_4_0125_PREVIEW         = "gpt-4-0125-preview"
      GPT_4_1106_PREVIEW         = "gpt-4-1106-preview"
      GPT_4_1106_VISION_PREVIEW  = "gpt-4-1106-vision-preview"
      GPT_4_VISION_PREVIEW       = "gpt-4-vision-preview"
      GPT_4                      = "gpt-4"
      GPT_4_0613                 = "gpt-4-0613"
      GPT_4_32K                  = "gpt-4-32k"
      GPT_4_32K_0613             = "gpt-4-32k-0613"
      O4_MINI_2025_04_16         = "o4-mini-2025-04-16"
      O4_MINI                    = "o4-mini"
      O3                         = "o3"
      O3_MINI                    = "o3-mini"
      O3_MINI_2025_01_31         = "o3-mini-2025-01-31"
      O1_PRO                     = "o1-pro"
      O1                         = "o1"
      O1_2024_12_17              = "o1-2024-12-17"
      O1_PREVIEW                 = "o1-preview"
      O1_PREVIEW_2024_09_12      = "o1-preview-2024-09-12"
      O1_MINI                    = "o1-mini"
      O1_MINI_2024_09_12         = "o1-mini-2024-09-12"
      GPT_4_1_MINI               = "gpt-4.1-mini"
      GPT_4_1_NANO               = "gpt-4.1-nano"
      GPT_4_1_2025_04_14         = "gpt-4.1-2025-04-14"
      GPT_4_1                    = "gpt-4.1"

      # GPT-6 models that call function tools on Chat Completions only at
      # `reasoning_effort: "none"`, and those that do not support "none" at all,
      # so never call tools there (upstream #2632).
      # GPT-5 and later, and the numeric o-series, reject the legacy
      # `max_tokens` and take `max_completion_tokens` instead. A multi-digit
      # GPT major version is not a family match, and a compatible server's
      # model name (for example `gpt-oss-120b`) is not a family (upstream
      # `is_openai_reasoning_model`).
      def self.openai_reasoning_model?(model : String) : Bool
        numbered_gpt_family?(model, 5) || o_series?(model)
      end

      private def self.numbered_gpt_family?(model : String, lowest : Int32) : Bool
        return false unless model.starts_with?("gpt-")

        major = model["gpt-".size..].split(/[.\-]/, 2).first?
        return false unless major && major.size == 1

        value = major.to_i?
        !value.nil? && value >= lowest
      end

      private def self.o_series?(model : String) : Bool
        chars = model.chars
        return false unless chars[0]? == 'o'
        return false unless (digit = chars[1]?) && digit.ascii_number?

        following = chars[2]?
        following.nil? || following == '-' || following.ascii_number?
      end

      # Rename a reasoning model's output cap to the modern spelling, moving a
      # caller-supplied legacy cap and preserving an explicit modern one
      # (upstream `request_body` with `modern_output_cap`).
      def self.rename_output_cap(body : JSON::Any) : JSON::Any
        hash = body.as_h?
        return body unless hash

        removed = hash["max_tokens"]?
        return body unless removed

        hash.delete("max_tokens")
        unless hash.has_key?("max_completion_tokens")
          hash["max_completion_tokens"] = removed
        end
        body
      end

      struct OpenAIUsage
        include JSON::Serializable
        include Crig::Completion::GetTokenUsage

        struct PromptTokensDetails
          include JSON::Serializable

          @[JSON::Field(key: "cached_tokens")]
          getter cached_tokens : Int32 = 0
          @[JSON::Field(key: "audio_tokens")]
          getter audio_tokens : Int32 = 0
          @[JSON::Field(key: "cache_write_tokens")]
          getter cache_write_tokens : Int32? = nil

          def initialize(@cached_tokens : Int32 = 0, @audio_tokens : Int32 = 0, @cache_write_tokens : Int32? = nil)
          end
        end

        struct CompletionTokensDetails
          include JSON::Serializable

          @[JSON::Field(key: "reasoning_tokens")]
          getter reasoning_tokens : Int32 = 0

          def initialize(@reasoning_tokens : Int32 = 0)
          end
        end

        @[JSON::Field(key: "prompt_tokens")]
        getter prompt_tokens : Int32
        @[JSON::Field(key: "completion_tokens")]
        getter completion_tokens : Int32?
        @[JSON::Field(key: "total_tokens")]
        getter total_tokens : Int32
        @[JSON::Field(key: "prompt_tokens_details")]
        getter prompt_tokens_details : PromptTokensDetails?
        @[JSON::Field(key: "completion_tokens_details")]
        getter completion_tokens_details : CompletionTokensDetails?
        # Mistral reports cache hits here, sometimes beside the structured
        # detail block (which wins when both are present).
        @[JSON::Field(key: "num_cached_tokens")]
        getter num_cached_tokens : Int32?
        @[JSON::Field(key: "queue_time")]
        getter queue_time : Float64?
        @[JSON::Field(key: "prompt_time")]
        getter prompt_time : Float64?
        @[JSON::Field(key: "completion_time")]
        getter completion_time : Float64?
        @[JSON::Field(key: "total_time")]
        getter total_time : Float64?

        def initialize(
          @prompt_tokens : Int32 = 0,
          @total_tokens : Int32 = 0,
          @completion_tokens : Int32? = nil,
          @prompt_tokens_details : PromptTokensDetails? = nil,
          @completion_tokens_details : CompletionTokensDetails? = nil,
          @num_cached_tokens : Int32? = nil,
          @queue_time : Float64? = nil,
          @prompt_time : Float64? = nil,
          @completion_time : Float64? = nil,
          @total_time : Float64? = nil,
        )
        end

        def token_usage : Crig::Completion::Usage?
          to_crig_usage
        end

        # Prompt tokens plus audio only when that sum and the output match the
        # reported total: a Voxtral turn reports audio beside the prompt, while
        # an ordinary detail block leaves the prompt untouched (upstream #2631).
        private def adjusted_input_tokens : Int32
          audio = @prompt_tokens_details.try(&.audio_tokens) || 0
          beside = @prompt_tokens + audio
          accounted = beside + (@completion_tokens || 0)
          if audio != 0 && accounted == @total_tokens
            beside
          else
            @prompt_tokens
          end
        end

        # `reliable_reasoning_count` mirrors the dialect quirk of the same
        # name (upstream #2631): a dialect whose reasoning count cannot be
        # trusted leaves it unreported.
        def to_crig_usage(reliable_reasoning_count : Bool = true) : Crig::Completion::Usage
          input_tokens = adjusted_input_tokens
          # The output is the reported count, else the total's remainder: a
          # malformed total below the prompt leaves no output rather than a
          # negative one (upstream `saturating_sub`).
          output_tokens = @completion_tokens || (input_tokens < @total_tokens ? @total_tokens - input_tokens : 0)
          cached = @prompt_tokens_details.try(&.cached_tokens)
          cached = @num_cached_tokens if cached.nil?
          reasoning = @completion_tokens_details.try(&.reasoning_tokens) || 0
          reasoning = 0 unless reliable_reasoning_count
          Crig::Completion::Usage.new(
            input_tokens: unsigned(input_tokens),
            output_tokens: unsigned(output_tokens),
            total_tokens: unsigned(@total_tokens),
            cached_input_tokens: unsigned(cached || 0),
            cache_creation_input_tokens: unsigned(@prompt_tokens_details.try(&.cache_write_tokens) || 0),
            reasoning_tokens: unsigned(reasoning),
          )
        end

        # A negative count a broken reply stated is no count.
        private def unsigned(count : Int32) : UInt64
          count >= 0 ? count.to_u64 : 0_u64
        end
      end

      module Chat
        struct AudioAssistant
          include JSON::Serializable

          getter id : String

          def initialize(@id : String)
          end
        end

        enum SystemContentType
          Text

          def to_wire : String
            "text"
          end
        end

        struct SystemContent
          include JSON::Serializable

          @[JSON::Field(key: "type")]
          getter type : SystemContentType = SystemContentType::Text
          getter text : String

          def initialize(@text : String, @type : SystemContentType = SystemContentType::Text)
          end

          def self.from_string(text : String) : self
            new(text)
          end
        end

        struct AssistantContent
          enum Kind
            Text
            Refusal
          end

          getter kind : Kind
          getter text : String

          def initialize(@kind : Kind, @text : String)
          end

          def self.text(text : String) : self
            new(Kind::Text, text)
          end

          def self.refusal(text : String) : self
            new(Kind::Refusal, text)
          end

          def self.from_string(text : String) : self
            self.text(text)
          end

          def to_json_value : JSON::Any
            OpenAI.build_json_any do |json|
              json.object do
                case @kind
                in .text?
                  json.field "type", "text"
                  json.field "text", @text
                in .refusal?
                  json.field "type", "refusal"
                  json.field "refusal", @text
                end
              end
            end
          end

          def to_completion_content : Crig::Completion::AssistantContent
            Crig::Completion::AssistantContent.text(@text)
          end
        end

        struct ImageUrl
          include JSON::Serializable

          getter url : String
          getter detail : String = "auto"

          def initialize(@url : String, @detail : String = "auto")
          end
        end

        struct InputAudio
          include JSON::Serializable

          getter data : String
          getter format : String

          def initialize(@data : String, @format : String)
          end
        end

        # A `file` content part: inline base64 (`file_data` + `filename`) or a
        # provider-side `file_id`.
        struct FileData
          include JSON::Serializable

          @[JSON::Field(key: "file_data", emit_null: false)]
          getter file_data : String?
          @[JSON::Field(emit_null: false)]
          getter filename : String?
          @[JSON::Field(key: "file_id", emit_null: false)]
          getter file_id : String?

          def initialize(@file_data : String? = nil, @filename : String? = nil, @file_id : String? = nil)
          end
        end

        # A `video_url` content part: a public URL or a base64 data URI, as the
        # OpenAI-compatible providers that carry video (OpenRouter) send it.
        struct VideoUrl
          include JSON::Serializable

          getter url : String

          def initialize(@url : String)
          end
        end

        struct UserContent
          enum Kind
            Text
            Image
            Audio
            File
            Video
          end

          getter kind : Kind
          getter text : String?
          getter image_url : ImageUrl?
          getter input_audio : InputAudio?
          getter file : FileData?
          getter video_url : VideoUrl?

          def initialize(
            @kind : Kind,
            @text : String? = nil,
            @image_url : ImageUrl? = nil,
            @input_audio : InputAudio? = nil,
            @file : FileData? = nil,
            @video_url : VideoUrl? = nil,
          )
          end

          def self.text(text : String) : self
            new(Kind::Text, text: text)
          end

          def self.image(url : String, detail : String = "auto") : self
            new(Kind::Image, image_url: ImageUrl.new(url, detail))
          end

          def self.audio(data : String, format : String) : self
            new(Kind::Audio, input_audio: InputAudio.new(data, format))
          end

          def self.file(file : FileData) : self
            new(Kind::File, file: file)
          end

          def self.video(url : String) : self
            new(Kind::Video, video_url: VideoUrl.new(url))
          end

          def self.from_string(text : String) : self
            self.text(text)
          end

          def to_json_value : JSON::Any
            OpenAI.build_json_any do |json|
              json.object do
                case @kind
                in .text?
                  json.field "type", "text"
                  json.field "text", @text
                in .image?
                  image = @image_url || raise Crig::EncodeError.request("Missing OpenAI image content")
                  json.field "type", "image_url"
                  json.field "image_url" do
                    image.to_json(json)
                  end
                in .audio?
                  audio = @input_audio || raise Crig::EncodeError.request("Missing OpenAI input audio content")
                  json.field "type", "input_audio"
                  json.field "input_audio" do
                    audio.to_json(json)
                  end
                in .file?
                  file = @file || raise Crig::EncodeError.request("Missing OpenAI file content")
                  json.field "type", "file"
                  json.field "file" do
                    file.to_json(json)
                  end
                in .video?
                  video = @video_url || raise Crig::EncodeError.request("Missing OpenAI video content")
                  json.field "type", "video_url"
                  json.field "video_url" do
                    video.to_json(json)
                  end
                end
              end
            end
          end
        end

        struct ToolResultContent
          getter type : ToolResultContentType
          getter text : String?
          getter image_url : ImageUrl?

          def initialize(
            @text : String? = nil,
            @type : ToolResultContentType = ToolResultContentType::Text,
            @image_url : ImageUrl? = nil,
          )
          end

          def self.from_string(text : String) : self
            new(text)
          end

          def self.image(url : String, detail : String = "auto") : self
            new(type: ToolResultContentType::ImageUrl, image_url: ImageUrl.new(url, detail))
          end

          def has_image? : Bool
            @type.image_url?
          end

          # The text of this part, or nil for a non-text part (upstream
          # `ToolResultContent::as_text`).
          def as_text? : String?
            @type.text? ? @text : nil
          end

          # A part tagged by its wire spelling (upstream's `#[serde(tag = "type")]`
          # over `text`/`image_url`), so a recorded tool result round-trips
          # rather than only being written.
          def self.new(pull : JSON::PullParser) : self
            object = JSON::Any.new(pull).as_h? ||
                     raise Crig::ProviderError.response("OpenAI tool-result content must be an object")
            case object["type"]?.try(&.as_s?)
            when "text"
              from_string(object["text"]?.try(&.as_s?) || "")
            when "image_url"
              image = object["image_url"]? ||
                      raise Crig::ProviderError.response("OpenAI image part is missing its image_url")
              new(type: ToolResultContentType::ImageUrl, image_url: ImageUrl.from_json(image.to_json))
            else
              raise Crig::ProviderError.response(
                "Unsupported OpenAI tool-result content type: #{object["type"]?.try(&.as_s?)}"
              )
            end
          end

          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field "type", @type.to_wire
              if text = @text
                json.field "text", text
              end
              if image = @image_url
                json.field "image_url" { image.to_json(json) }
              end
            end
          end
        end

        struct ToolResultContentValue
          enum Kind
            Array
            String
          end

          getter kind : Kind
          getter array_value : Array(ToolResultContent)?
          getter string_value : String?

          def initialize(@kind : Kind, @array_value : Array(ToolResultContent)? = nil, @string_value : String? = nil)
          end

          def self.from_string(text : String, use_array_format : Bool = false) : self
            if use_array_format
              new(Kind::Array, array_value: [ToolResultContent.from_string(text)])
            else
              new(Kind::String, string_value: text)
            end
          end

          def self.from_parts(parts : Array(ToolResultContent)) : self
            new(Kind::Array, array_value: parts)
          end

          def as_text : String
            case @kind
            in .array?
              (@array_value || [] of ToolResultContent).compact_map(&.as_text?).join('\n')
            in .string?
              @string_value || ""
            end
          end

          # Whether any block is an image, which cannot be flattened to a string.
          def has_image? : Bool
            @kind.array? && (@array_value || [] of ToolResultContent).any?(&.has_image?)
          end

          def to_array : self
            return self if @kind.array?
            self.class.from_string(@string_value || "", true)
          end

          def to_json_value : JSON::Any
            case @kind
            in .array?
              OpenAI.build_json_any do |json|
                json.array do
                  (@array_value || [] of ToolResultContent).each(&.to_json(json))
                end
              end
            in .string?
              JSON::Any.new(@string_value || "")
            end
          end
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
          # The raw string arguments when they were empty or did not parse, so
          # a truncated turn can drop the call instead of failing the reply.
          getter arguments_raw : String?

          def initialize(@name : String, @arguments : JSON::Any, @arguments_raw : String? = nil)
          end

          def to_json_value : JSON::Any
            OpenAI.build_json_any do |json|
              json.object do
                json.field "name", @name
                json.field "arguments", @arguments.to_json
              end
            end
          end
        end

        struct ToolCall
          getter id : String
          getter type : ToolType
          getter function : Function

          def initialize(@id : String, @function : Function, @type : ToolType = ToolType::Function)
          end

          def to_json_value : JSON::Any
            OpenAI.build_json_any do |json|
              json.object do
                json.field "id", @id
                json.field "type", @type.to_wire
                json.field "function" do
                  @function.to_json_value.to_json(json)
                end
              end
            end
          end
        end

        struct FunctionDefinition
          getter name : String
          getter description : String
          getter parameters : JSON::Any
          getter? strict : Bool?

          def initialize(@name : String, @description : String, @parameters : JSON::Any, @strict : Bool? = nil)
          end

          def to_json_value : JSON::Any
            OpenAI.build_json_any do |json|
              json.object do
                json.field "name", @name
                json.field "description", @description
                json.field "parameters" do
                  @parameters.to_json(json)
                end
                unless @strict.nil?
                  json.field "strict", @strict
                end
              end
            end
          end
        end

        struct ToolDefinition
          getter type : String
          getter function : FunctionDefinition

          def initialize(@function : FunctionDefinition, @type : String = "function")
          end

          def self.from_tool(tool : Crig::Completion::ToolDefinition) : self
            new(FunctionDefinition.new(tool.name.to_s, tool.description, tool.parameters))
          end

          def with_strict : self
            self.class.new(
              FunctionDefinition.new(
                @function.name,
                @function.description,
                OpenAI.sanitize_schema(@function.parameters),
                true,
              ),
              @type,
            )
          end

          def to_json_value : JSON::Any
            OpenAI.build_json_any do |json|
              json.object do
                json.field "type", @type
                json.field "function" do
                  @function.to_json_value.to_json(json)
                end
              end
            end
          end
        end

        # How the Chat body spells a tool choice (upstream
        # `providers::openai::completion::ToolChoice`, #2538): one of the three
        # modes, or one named function.
        struct ToolChoice
          enum Kind
            Auto
            None
            Required
            # Force one specific function:
            # `{"type":"function","function":{"name":…}}`.
            Function
          end

          getter kind : Kind
          # The function a `Function` choice forces; nil for every other kind.
          getter name : String?

          def initialize(@kind : Kind, @name : String? = nil)
          end

          def auto? : Bool
            @kind.auto?
          end

          def none? : Bool
            @kind.none?
          end

          def required? : Bool
            @kind.required?
          end

          def function? : Bool
            @kind.function?
          end

          def self.auto : self
            new(Kind::Auto)
          end

          def self.none : self
            new(Kind::None)
          end

          def self.required : self
            new(Kind::Required)
          end

          def self.function(name : String) : self
            new(Kind::Function, name)
          end

          # The `tool_choice` value the body carries: a mode is a plain string,
          # a forced function an object naming it.
          def to_wire : JSON::Any
            case @kind
            in .auto?
              JSON::Any.new("auto")
            in .none?
              JSON::Any.new("none")
            in .required?
              JSON::Any.new("required")
            in .function?
              JSON::Any.new({
                "type"     => JSON::Any.new("function"),
                "function" => JSON::Any.new({
                  "name" => JSON::Any.new(@name || ""),
                }),
              })
            end
          end
        end

        struct Message
          enum Kind
            System
            User
            Assistant
            ToolResult
          end

          getter kind : Kind
          getter system_content : Crig::OneOrMany(SystemContent)?
          getter user_content : Crig::OneOrMany(UserContent)?
          getter assistant_content : Array(AssistantContent)
          getter refusal : String?
          getter audio : AudioAssistant?
          getter name : String?
          getter tool_calls : Array(ToolCall)
          getter reasoning_content : String?
          # Structured reasoning details a gateway forwards from its upstream.
          # The wire keeps them verbatim (upstream stores them in the provider
          # item); replay decides what is current.
          getter reasoning_details : Array(JSON::Any)
          getter tool_call_id : String?
          getter tool_result_content : ToolResultContentValue?

          def initialize(
            @kind : Kind,
            @system_content : Crig::OneOrMany(SystemContent)? = nil,
            @user_content : Crig::OneOrMany(UserContent)? = nil,
            @assistant_content : Array(AssistantContent) = [] of AssistantContent,
            @refusal : String? = nil,
            @audio : AudioAssistant? = nil,
            @name : String? = nil,
            @tool_calls : Array(ToolCall) = [] of ToolCall,
            @reasoning_content : String? = nil,
            @tool_call_id : String? = nil,
            @tool_result_content : ToolResultContentValue? = nil,
            @reasoning_details : Array(JSON::Any) = [] of JSON::Any,
          )
          end

          # This message without its hidden reasoning: a dialect that rejects
          # `reasoning_content` replays the turn's visible content only.
          def without_reasoning : self
            return self unless @kind.assistant?

            self.class.new(
              @kind,
              @system_content,
              @user_content,
              @assistant_content,
              @refusal,
              @audio,
              @name,
              @tool_calls,
              nil,
              @tool_call_id,
              @tool_result_content,
              @reasoning_details,
            )
          end

          def self.system(content : String) : self
            new(Kind::System, system_content: Crig::OneOrMany(SystemContent).one(SystemContent.from_string(content)))
          end

          def self.user(content : Crig::OneOrMany(UserContent), name : String? = nil) : self
            new(Kind::User, user_content: content, name: name)
          end

          def self.assistant(content : Array(AssistantContent), tool_calls : Array(ToolCall) = [] of ToolCall, refusal : String? = nil, audio : AudioAssistant? = nil, name : String? = nil, reasoning_content : String? = nil, reasoning_details : Array(JSON::Any) = [] of JSON::Any) : self
            new(
              Kind::Assistant,
              assistant_content: content,
              tool_calls: tool_calls,
              refusal: refusal,
              audio: audio,
              name: name,
              reasoning_content: reasoning_content,
              reasoning_details: reasoning_details,
            )
          end

          def self.tool_result(tool_call_id : String, content : ToolResultContentValue) : self
            new(Kind::ToolResult, tool_call_id: tool_call_id, tool_result_content: content)
          end

          # The tool id slots this message carries: one per call, one per
          # result (upstream `message_with_tool_ids`'s slot walk).
          def tool_slot_count : Int32
            kind.tool_result? ? 1 : @tool_calls.size
          end

          # This message with its tool ids replaced by `ids`, in source order.
          def with_tool_ids(ids : Array(String)) : self
            if kind.tool_result?
              return self.class.new(
                @kind,
                tool_call_id: ids.first,
                tool_result_content: @tool_result_content,
              )
            end

            calls = @tool_calls.each_with_index.map do |call, index|
              ToolCall.new(ids[index], call.function, call.type)
            end.to_a
            self.class.new(
              @kind,
              assistant_content: @assistant_content,
              refusal: @refusal,
              audio: @audio,
              name: @name,
              tool_calls: calls,
              reasoning_content: @reasoning_content,
              reasoning_details: @reasoning_details,
            )
          end

          # Assign one source message's planned ids across the messages it
          # converted to. Conversion may split or drop text and reasoning but
          # keeps every call and result, so the counts must agree; a message
          # the plan does not cover is left alone.
          def self.assign_wire_tool_ids(
            converted : Array(Message),
            spellings : Array(String),
            message_index : Int32,
          ) : Nil
            slots = converted.sum(&.tool_slot_count)
            if slots != spellings.size
              raise Crig::Providers::Internal::WireSlotCount.new(message_index, spellings.size, slots)
            end

            offset = 0
            converted.each_with_index do |message, index|
              size = message.tool_slot_count
              next if size.zero?

              converted[index] = message.with_tool_ids(spellings[offset, size])
              offset += size
            end
          end

          def self.from_json_value(value : JSON::Any) : self
            hash = value.as_h
            case hash["role"].as_s
            when "system", "developer"
              content = parse_system_content(hash["content"])
              new(Kind::System, system_content: content, name: hash["name"]?.try(&.as_s?))
            when "user"
              content = parse_user_content(hash["content"])
              new(Kind::User, user_content: content, name: hash["name"]?.try(&.as_s?))
            when "assistant"
              assistant_content = parse_assistant_content(hash["content"]?)
              tool_calls = hash["tool_calls"]?.try(&.as_a?).try(&.map { |entry| parse_tool_call(entry) }) || [] of ToolCall
              new(
                Kind::Assistant,
                assistant_content: assistant_content,
                refusal: hash["refusal"]?.try(&.as_s?),
                audio: hash["audio"]?.try { |audio| AudioAssistant.from_json(audio.to_json) },
                name: hash["name"]?.try(&.as_s?),
                tool_calls: tool_calls,
                reasoning_content: hash["reasoning_content"]?.try(&.as_s?) || hash["reasoning"]?.try(&.as_s?),
                reasoning_details: hash["reasoning_details"]?.try(&.as_a?) || [] of JSON::Any,
              )
            when "tool"
              content = parse_tool_result_content(hash["content"])
              new(Kind::ToolResult, tool_call_id: hash["tool_call_id"].as_s, tool_result_content: content)
            else
              raise Crig::ProviderError.response("Unsupported OpenAI message role: #{hash["role"].as_s}")
            end
          end

          # ameba:disable Metrics/CyclomaticComplexity
          def to_json_value : JSON::Any
            case @kind
            in .system?
              OpenAI.build_json_any do |json|
                json.object do
                  json.field "role", "system"
                  json.field "content" do
                    content = @system_content || raise Crig::ProviderError.response("Missing OpenAI system content")
                    if content.size == 1
                      content.first.to_json(json)
                    else
                      json.array { content.each(&.to_json(json)) }
                    end
                  end
                  json.field "name", @name unless @name.nil?
                end
              end
            in .user?
              OpenAI.build_json_any do |json|
                json.object do
                  json.field "role", "user"
                  json.field "content" do
                    content = @user_content || raise Crig::ProviderError.response("Missing OpenAI user content")
                    if content.size == 1 && content.first.kind.text?
                      json.string(content.first.text || "")
                    else
                      json.array { content.each(&.to_json_value.to_json(json)) }
                    end
                  end
                  json.field "name", @name unless @name.nil?
                end
              end
            in .assistant?
              OpenAI.build_json_any do |json|
                json.object do
                  json.field "role", "assistant"
                  unless @assistant_content.empty?
                    json.field "content" do
                      json.array { @assistant_content.each(&.to_json_value.to_json(json)) }
                    end
                  end
                  json.field "refusal", @refusal unless @refusal.nil?
                  if audio = @audio
                    json.field "audio" { audio.to_json(json) }
                  end
                  json.field "name", @name unless @name.nil?
                  unless @tool_calls.empty?
                    json.field "tool_calls" do
                      json.array { @tool_calls.each(&.to_json_value.to_json(json)) }
                    end
                  end
                  json.field "reasoning_content", @reasoning_content unless @reasoning_content.nil?
                  unless @reasoning_details.empty?
                    json.field "reasoning_details" do
                      json.array { @reasoning_details.each(&.to_json(json)) }
                    end
                  end
                end
              end
            in .tool_result?
              OpenAI.build_json_any do |json|
                json.object do
                  json.field "role", "tool"
                  json.field "tool_call_id", @tool_call_id
                  json.field "content" do
                    (@tool_result_content || raise Crig::ProviderError.response("Missing OpenAI tool result content")).to_json_value.to_json(json)
                  end
                end
              end
            end
          end

          # ameba:enable Metrics/CyclomaticComplexity

          private def self.parse_system_content(value : JSON::Any) : Crig::OneOrMany(SystemContent)
            if text = value.as_s?
              Crig::OneOrMany(SystemContent).one(SystemContent.from_string(text))
            else
              Crig::OneOrMany(SystemContent).many(value.as_a.map { |entry| SystemContent.from_json(entry.to_json) })
            end
          end

          private def self.parse_user_content(value : JSON::Any) : Crig::OneOrMany(UserContent)
            if text = value.as_s?
              Crig::OneOrMany(UserContent).one(UserContent.from_string(text))
            else
              Crig::OneOrMany(UserContent).many(value.as_a.map { |entry| parse_user_content_entry(entry) })
            end
          end

          private def self.parse_user_content_entry(value : JSON::Any) : UserContent
            hash = value.as_h
            case hash["type"].as_s
            when "text"
              UserContent.text(hash["text"].as_s)
            when "image_url"
              image = hash["image_url"]
              UserContent.new(UserContent::Kind::Image, image_url: ImageUrl.from_json(image.to_json))
            when "input_audio"
              audio = hash["input_audio"]
              UserContent.new(UserContent::Kind::Audio, input_audio: InputAudio.from_json(audio.to_json))
            when "file"
              UserContent.file(FileData.from_json(hash["file"].to_json))
            when "video_url"
              UserContent.video(hash["video_url"]["url"].as_s)
            else
              raise Crig::ProviderError.response("Unsupported OpenAI user content type: #{hash["type"].as_s}")
            end
          end

          private def self.parse_assistant_content(value : JSON::Any?) : Array(AssistantContent)
            return [] of AssistantContent unless value
            return [] of AssistantContent if value.raw.nil?
            if text = value.as_s?
              [AssistantContent.text(text)]
            else
              value.as_a.map do |entry|
                hash = entry.as_h
                case hash["type"].as_s
                when "text"
                  AssistantContent.text(hash["text"].as_s)
                when "refusal"
                  AssistantContent.refusal(hash["refusal"].as_s)
                else
                  raise Crig::ProviderError.response("Unsupported OpenAI assistant content type: #{hash["type"].as_s}")
                end
              end
            end
          end

          private def self.parse_tool_call(value : JSON::Any) : ToolCall
            hash = value.as_h
            type = hash["type"]?.try(&.as_s?) || "function"
            unless type == "function"
              raise Crig::ProviderError.response("Unsupported OpenAI tool call type: #{type}")
            end
            function = hash["function"]
            name = function["name"].as_s
            id = hash["id"].as_s
            raw = function["arguments"].as_s?
            if raw.nil?
              ToolCall.new(id, Function.new(name, function["arguments"]))
            elsif raw.strip.empty?
              # An empty string is a parameterless call, but under truncation
              # it means the turn ended before the first argument token.
              ToolCall.new(id, Function.new(name, JSON.parse("{}"), raw))
            else
              begin
                ToolCall.new(id, Function.new(name, JSON.parse(raw)))
              rescue JSON::ParseException
                # Keep the raw text so the choice can decide, from its
                # finish reason, whether to drop the truncated call or fail.
                ToolCall.new(id, Function.new(name, JSON::Any.new(nil), raw))
              end
            end
          end

          private def self.parse_tool_result_content(value : JSON::Any) : ToolResultContentValue
            if string = value.as_s?
              ToolResultContentValue.from_string(string)
            else
              ToolResultContentValue.new(
                ToolResultContentValue::Kind::Array,
                array_value: value.as_a.map { |entry| ToolResultContent.from_json(entry.to_json) },
              )
            end
          end

          private def self.parse_json_or_string(value : String) : JSON::Any
            JSON.parse(value)
          rescue
            JSON::Any.new(value)
          end
        end
      end

      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : CompletionsClient
        getter model : String
        getter? strict_tools : Bool
        getter? tool_result_array_content : Bool

        def initialize(
          @client : CompletionsClient,
          @model : String,
          @strict_tools : Bool = false,
          @tool_result_array_content : Bool = false,
        )
        end

        def self.with_model(client : CompletionsClient, model : String) : self
          new(client, model)
        end

        def with_model(model : String) : self
          self.class.new(@client, model, @strict_tools, @tool_result_array_content)
        end

        def with_strict_tools : self
          self.class.new(@client, @model, true, @tool_result_array_content)
        end

        def with_tool_result_array_content : self
          self.class.new(@client, @model, @strict_tools, true)
        end

        def composes_native_output_with_tools? : Bool
          @client.completion_wire(@model).describe.capabilities.completion.composes_native_output_with_tools?
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # A unary turn goes through the v0.43 wire (upstream #2538): the same
        # encoder and decoder the streamed path uses, so a reply normalizes one
        # way whichever shape the provider sends. The transport keeps a
        # refused reply's status, body and request id on the error.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span(@client.config.dialect.name, @model, request.preamble, nil)

          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        # This model as its configured route and transport. The wire is the
        # client's configuration's (upstream `wire::Chat`, whose every endpoint
        # fact comes from `provider.dialect`), with this handle's two options
        # on top. The wire names the endpoint path; the client owns the host, so
        # the transport resolves the request's target against the base URL's
        # origin (the base may carry a `/v1` prefix the path already repeats).
        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::OpenAiWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = @client.completion_wire(@model)
          wire = wire.with_strict_tools if @strict_tools
          wire = wire.with_tool_result_array_content if @tool_result_array_content
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        # Stream native indexed items and finish with the original folded response.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          wire_model.stream(request)
        end
      end

      struct CompletionsClient
        include Crig::CompletionClient(Crig::Providers::OpenAI::CompletionModel)
      end
    end
  end
end
