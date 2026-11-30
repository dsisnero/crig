require "./wire/chat/passthrough_tools"
require "http/client"
require "./wire/chat/reasoning_detail"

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
      TOOLS_ONLY_WITHOUT_REASONING = [GPT_6_SOL, GPT_6_LUNA]
      NO_TOOLS_ON_CHAT             = [GPT_6_ASTRA, GPT_6_1_SOL]

      # Whether `model` is `id` or one of its dated snapshots (`<id>-YYYY-MM-DD`).
      def self.model_matches?(model : String, id : String) : Bool
        rest = model.starts_with?(id) ? model[id.size..] : nil
        !rest.nil? && (rest.empty? || rest.starts_with?("-20"))
      end

      # Refuse a Chat Completions request with function tools on a GPT-6 model
      # that would answer it with a 400, naming the fix. A caller who already
      # sends `reasoning_effort: "none"` where the model takes it is not refused
      # (upstream #2632).
      def self.refuse_tools_on_reasoning_chat!(model : String, tools : Array, additional_params : JSON::Any?) : Nil
        return if tools.empty?

        if NO_TOOLS_ON_CHAT.any? { |id| model_matches?(model, id) }
          raise Crig::EncodeError.request(
            "#{model} cannot call function tools on Chat Completions: it takes them there only " \
            "at reasoning_effort \"none\", which it does not support. Use the Responses wire.")
        end

        effort_none = additional_params.try { |params| params["reasoning_effort"]?.try(&.as_s?) } == "none"
        if !effort_none && TOOLS_ONLY_WITHOUT_REASONING.any? { |id| model_matches?(model, id) }
          raise Crig::EncodeError.request(
            "#{model} calls function tools on Chat Completions only at reasoning_effort \"none\": " \
            "send `\"reasoning_effort\": \"none\"` in additional_params, or use the Responses wire.")
        end
      end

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
          output_tokens = @completion_tokens || (@total_tokens - input_tokens)
          cached = @prompt_tokens_details.try(&.cached_tokens)
          cached = @num_cached_tokens if cached.nil?
          reasoning = @completion_tokens_details.try(&.reasoning_tokens.to_i64) || 0_i64
          reasoning = 0_i64 unless reliable_reasoning_count
          Crig::Completion::Usage.new(
            input_tokens: input_tokens.to_i64,
            output_tokens: output_tokens.to_i64,
            total_tokens: @total_tokens.to_i64,
            cached_input_tokens: (cached || 0).to_i64,
            cache_creation_input_tokens: (@prompt_tokens_details.try(&.cache_write_tokens) || 0).to_i64,
            reasoning_tokens: reasoning,
          )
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
          # Structured reasoning details a gateway forwards from its upstream
          # (upstream `ReasoningDetails`, #2538): modeled on both sides, so a
          # decoded turn replays with its signatures and blobs intact.
          getter reasoning_details : Array(Wire::Chat::ReasoningDetail)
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
            @reasoning_details : Array(Wire::Chat::ReasoningDetail) = [] of Wire::Chat::ReasoningDetail,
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

          def self.assistant(content : Array(AssistantContent), tool_calls : Array(ToolCall) = [] of ToolCall, refusal : String? = nil, audio : AudioAssistant? = nil, name : String? = nil, reasoning_content : String? = nil, reasoning_details : Array(Wire::Chat::ReasoningDetail) = [] of Wire::Chat::ReasoningDetail) : self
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

          # OpenAI Chat Completions reports a structured-output refusal beside
          # `content: null`. Treat it as visible assistant text only when no
          # content part is already visible; otherwise the wire's text wins and
          # the refusal must not be duplicated during replay or normalization.
          def self.assistant_refusal_fallback(content : Array(AssistantContent), refusal : String?) : String?
            return if refusal.nil? || refusal.empty?
            return if content.any? { |part| !part.text.empty? }

            refusal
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
                reasoning_details: Wire::Chat::ReasoningDetail.details(hash["reasoning_details"]?.try(&.as_a?) || [] of JSON::Any),
              )
            when "tool"
              content = parse_tool_result_content(hash["content"])
              new(Kind::ToolResult, tool_call_id: hash["tool_call_id"].as_s, tool_result_content: content)
            else
              raise Crig::ProviderError.response("Unsupported OpenAI message role: #{hash["role"].as_s}")
            end
          end

          # Apply the choice-level tool-call truncation policy (upstream #2532):
          # under a `length` terminal, a call whose arguments were empty or did
          # not parse is dropped (the turn was cut off); otherwise the rest of
          # the turn survives and an unusable call stays loud.
          def self.apply_tool_call_policy(message : Message, finish_reason : String) : Message
            return message if message.tool_calls.empty?

            truncated = finish_reason == "length"
            kept = [] of ToolCall
            message.tool_calls.each do |call|
              if raw = call.function.arguments_raw
                next if truncated
                unless raw.strip.empty?
                  raise Crig::ProviderError.response("OpenAI tool call arguments are not valid JSON")
                end
              end
              kept << call
            end
            return message if kept.size == message.tool_calls.size

            Message.new(
              message.kind,
              message.system_content,
              message.user_content,
              message.assistant_content,
              message.refusal,
              message.audio,
              message.name,
              kept,
              message.reasoning_content,
              message.tool_call_id,
              message.tool_result_content,
            )
          end

          # The `image_url` a tool-result image becomes. Error messages never
          # expose raw image bytes (upstream #2613).
          private def self.tool_result_image_url(image : Crig::Completion::Image) : String
            case image.data.kind
            in .url?
              image.data.string_value || raise Crig::EncodeError.request("OpenAI tool-result image URL is missing")
            in .base64?
              media_type = image.media_type || raise Crig::EncodeError.request(
                "a base64 image in a tool result needs a media type to build its data URI")
              data = image.data.string_value || raise Crig::EncodeError.request("OpenAI tool-result base64 image is missing")
              "data:#{Crig::Completion::MimeType.image_to_mime_type(media_type)};base64,#{data}"
            in .raw?
              raise Crig::EncodeError.request("raw image bytes are not supported in a tool result; encode as base64 first")
            in .file_id?
              raise Crig::EncodeError.request("a provider-side file id is not supported in a tool result on this surface; use a URL or base64")
            in .string?, .unknown?
              raise Crig::EncodeError.request("this image carries no usable source; use a URL or base64")
            end
          end

          # The `video_url` part a video becomes: a URL as it is, base64 bytes
          # as a data URI in their own mime type. A source a string cannot
          # carry is refused (upstream's `message::UserContent::Video` arm).
          private def self.video_user_content(video : Crig::Completion::Video) : UserContent
            data = video.data
            case data.kind
            in .url?
              UserContent.video(data.string_value || raise Crig::EncodeError.request("Video has no data"))
            in .base64?
              media_type = video.media_type || raise Crig::EncodeError.request(
                "Video media type required for base64 encoding")
              bytes = data.string_value || raise Crig::EncodeError.request("Video has no data")
              mime = Crig::Completion::MimeType.video_to_mime_type(media_type)
              UserContent.video("data:#{mime};base64,#{bytes}")
            in .raw?
              raise Crig::EncodeError.request("Raw bytes not supported for video, encode as base64 first")
            in .file_id?
              raise Crig::EncodeError.request("File IDs are not supported for video")
            in .string?
              raise Crig::EncodeError.request("String source not supported for video")
            in .unknown?
              raise Crig::EncodeError.request("Video has no data")
            end
          end

          # The `file` part a PDF or provider file-id document becomes, or a
          # literal text part for a non-PDF document (upstream #2613).
          private def self.document_user_content(document : Crig::Completion::Document, allow_linked_pdfs : Bool) : UserContent
            data = document.data
            if data.kind.file_id?
              return UserContent.file(FileData.new(file_id: data.string_value))
            end
            if document.media_type == Crig::Completion::DocumentMediaType::PDF
              if allow_linked_pdfs && data.kind.url?
                return UserContent.file(FileData.new(file_data: data.string_value, filename: "document.pdf"))
              end
              unless data.kind.base64?
                raise Crig::EncodeError.request("A PDF document must be base64 or a provider file id")
              end
              return UserContent.file(FileData.new(
                file_data: "data:application/pdf;base64,#{data.string_value || ""}",
                filename: "document.pdf",
              ))
            end
            case data.kind
            in .base64?, .string?
              UserContent.text(data.string_value || raise Crig::EncodeError.request("Document text is missing"))
            in .url?, .raw?, .unknown?
              raise Crig::EncodeError.request("Documents must be base64 or a string")
            in .file_id?
              UserContent.file(FileData.new(file_id: data.string_value))
            end
          end

          # ameba:disable Metrics/CyclomaticComplexity
          def self.from_core_message(
            message : Crig::Completion::Message,
            tool_result_array_content : Bool = false,
            supports_image_tool_results : Bool = false,
            issuers : Array(String) = [Crig::Providers::OpenAI::ISSUER],
            reasoning_details : Bool = false,
            allow_linked_pdfs : Bool = false,
          ) : Array(self)
            case message.role
            in .user?
              messages = [] of self
              pending_user_content = [] of UserContent

              message.content.each do |content|
                next unless user_content = content.as?(Crig::Completion::UserContent)
                case user_content.kind
                in .text?
                  text = user_content.text.try(&.text) || ""
                  pending_user_content << UserContent.text(text)
                in .image?
                  image = user_content.image || raise Crig::EncodeError.request("Missing image content")
                  case image.data.kind
                  in .url?
                    url = image.data.string_value || raise Crig::EncodeError.request("OpenAI image URL is missing")
                    pending_user_content << UserContent.image(url, image.detail.try(&.to_s.downcase) || "auto")
                  in .base64?
                    media_type = image.media_type.try { |value| Crig::Completion::MimeType.image_to_mime_type(value) } ||
                                 raise Crig::EncodeError.request("OpenAI Image URI must have media type")
                    detail = image.detail || Crig::Completion::ImageDetail::Auto
                    data = image.data.string_value || raise Crig::EncodeError.request("OpenAI base64 image is missing")
                    pending_user_content << UserContent.image("data:#{media_type};base64,#{data}", detail.to_s.downcase)
                  in .raw?, .string?, .file_id?, .unknown?
                    raise Crig::EncodeError.request("Unsupported document type: #{image.data.kind}")
                  end
                in .document?
                  document = user_content.document || raise Crig::EncodeError.request("Missing document content")
                  pending_user_content << document_user_content(document, allow_linked_pdfs)
                in .audio?
                  audio = user_content.audio || raise Crig::EncodeError.request("Missing audio content")
                  case audio.data.kind
                  in .base64?
                    data = audio.data.string_value || raise Crig::EncodeError.request("OpenAI audio data is missing")
                    pending_user_content << UserContent.audio(
                      data,
                      Crig::Completion::MimeType.audio_to_mime_type(audio.media_type || Crig::Completion::AudioMediaType::MP3).sub("audio/", ""),
                    )
                  in .url?, .raw?, .file_id?, .unknown?, .string?
                    raise Crig::EncodeError.request("URLs are not supported for audio")
                  end
                in .tool_result?
                  tool_result = user_content.tool_result || raise Crig::EncodeError.request("Missing tool result content")
                  unless pending_user_content.empty?
                    messages << user(Crig::OneOrMany(UserContent).many(pending_user_content))
                    pending_user_content = [] of UserContent
                  end
                  parts = tool_result.content.to_a.map do |entry|
                    if text = entry.text
                      ToolResultContent.from_string(text.text)
                    elsif value = entry.json_value
                      ToolResultContent.from_string(value.to_json)
                    elsif image = entry.image
                      if supports_image_tool_results
                        ToolResultContent.image(tool_result_image_url(image))
                      else
                        # Reject unsupported images instead of silently removing
                        # tool output (upstream #2613).
                        raise Crig::EncodeError.request(
                          "this provider does not accept an image in a tool result. " \
                          "Official OpenAI refuses it on Chat Completions (and the GPT-5 " \
                          "family accepts the request while ignoring the image); use the " \
                          "Responses API, which carries images in `function_call_output`, " \
                          "or a server that sets `SUPPORTS_IMAGE_TOOL_RESULTS` " \
                          "(llama.cpp does)",
                        )
                      end
                    else
                      raise Crig::EncodeError.request("OpenAI tool-result content carries no usable value")
                    end
                  end
                  # An image cannot be flattened to a string, so array form is
                  # forced regardless of `tool_result_array_content`.
                  content_value = if parts.any?(&.has_image?) || tool_result_array_content
                                    ToolResultContentValue.from_parts(parts)
                                  else
                                    ToolResultContentValue.from_string(parts.compact_map(&.as_text?).join('\n'))
                                  end
                  messages << self.tool_result(tool_result.wire_call_id, content_value)
                in .video?
                  video = user_content.video || raise Crig::EncodeError.request("Missing video content")
                  pending_user_content << video_user_content(video)
                end
              end

              unless pending_user_content.empty?
                messages << user(Crig::OneOrMany(UserContent).many(pending_user_content))
              end

              messages
            in .system?
              text = message.content.compact_map do |entry|
                entry.as?(Crig::Completion::UserContent).try(&.text.try(&.text))
              end.join('\n')
              text.empty? ? ([] of self) : [Message.system(text)]
            in .assistant?
              text_content = [] of AssistantContent
              tool_calls = [] of ToolCall
              reasoning_parts = [] of String
              details = [] of Wire::Chat::ReasoningDetail

              message.content.each do |entry|
                next unless assistant_content = entry.as?(Crig::Completion::AssistantContent)
                case assistant_content.kind
                in .text?
                  text = assistant_content.text || raise Crig::EncodeError.request("Missing assistant text content")
                  text_content << AssistantContent.text(text.text)
                in .tool_call?
                  tool_call = assistant_content.tool_call || raise Crig::EncodeError.request("Missing assistant tool call content")
                  tool_calls << ToolCall.new(
                    tool_call.id,
                    Function.new(tool_call.function.name, tool_call.function.arguments),
                  )
                in .reasoning?
                  # Only reasoning this dialect's issuers accept is replayed;
                  # reasoning sealed to another service (or left unsealed) is
                  # dropped.
                  issuer = assistant_content.reasoning_issuer
                  next unless issuer && issuers.any? { |name| Crig::Completion::Issuer.new(name).accepts(issuer) }

                  reasoning = assistant_content.reasoning || raise Crig::EncodeError.request("Missing assistant reasoning content")
                  if reasoning_details && !reasoning.content.empty?
                    # Structured replay preserves signatures and encrypted
                    # payloads; `index` numbers the entries across the whole
                    # message, the way the provider numbered what it sent.
                    id = reasoning.id.presence
                    base = details.size
                    reasoning.content.each_with_index do |part, offset|
                      details << Wire::Chat::ReasoningDetail.from_content(part, id, base + offset)
                    end
                    next
                  end

                  display_text = reasoning.display_text
                  reasoning_parts << display_text unless display_text.empty?
                in .image?
                  raise Crig::EncodeError.request("The OpenAI Completions API doesn't support image content in assistant messages!")
                in .opaque?
                  raise Crig::EncodeError.request("Opaque assistant content requires target-aware history replay")
                end
              end

              return [] of self if text_content.empty? && tool_calls.empty? && details.empty?
              reasoning_content = reasoning_parts.empty? ? nil : reasoning_parts.join('\n')
              [assistant(text_content, tool_calls, reasoning_content: reasoning_content, reasoning_details: details)]
            end
          end

          # ameba:enable Metrics/CyclomaticComplexity

          def to_core_message(issuer : String = Crig::Providers::OpenAI::ISSUER) : Crig::Completion::Message # ameba:disable Metrics/CyclomaticComplexity
            case @kind
            in .user?
              user_content = (@user_content || raise Crig::ProviderError.response("Response did not contain a valid user message")).map do |content|
                case content.kind
                in .text?
                  Crig::Completion::UserContent.text(content.text || "")
                in .image?
                  image = content.image_url || raise Crig::ProviderError.response("Missing OpenAI image content")
                  detail = Crig::Completion::ImageDetail.parse?(image.detail.capitalize) || Crig::Completion::ImageDetail::Auto
                  Crig::Completion::UserContent.image_url(image.url, nil, detail)
                in .audio?
                  audio = content.input_audio || raise Crig::ProviderError.response("Missing OpenAI audio content")
                  media_type = Crig::Completion::AudioMediaType.parse?(audio.format.upcase) || Crig::Completion::AudioMediaType::MP3
                  Crig::Completion::UserContent.audio_base64(audio.data, media_type)
                in .file?
                  file = content.file || raise Crig::ProviderError.response("Missing OpenAI file content")
                  if file_id = file.file_id
                    Crig::Completion::UserContent.document_file_id(file_id)
                  elsif data = file.file_data
                    # OpenAI's chat `file_data` is a base64 data URL; the port keeps
                    # it as text for now, as it did before #2685 (the decode path's
                    # encoding is registered for Phase 8 in plans/v44.md).
                    Crig::Completion::UserContent.document_text(data, Crig::Completion::DocumentMediaType::PDF)
                  else
                    raise Crig::ProviderError.response("OpenAI file content carries neither file_data nor file_id")
                  end
                in .video?
                  video = content.video_url || raise Crig::ProviderError.response("Missing OpenAI video content")
                  Crig::Completion::UserContent.video_url(video.url)
                end
              end
              widened_content = user_content.map { |content| content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) }
              content_one_or_many = Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(widened_content)
              Crig::Completion::Message.new(Crig::Completion::Message::Role::User, content_one_or_many)
            in .assistant?
              content = [] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent)
              if refusal = self.class.assistant_refusal_fallback(@assistant_content, @refusal)
                content << Crig::Completion::AssistantContent.text(refusal)
              else
                @assistant_content.each do |entry|
                  content << entry.to_completion_content
                end
              end
              @tool_calls.each do |tool_call|
                content << Crig::Completion::AssistantContent.tool_call(
                  tool_call.id,
                  tool_call.function.name,
                  tool_call.function.arguments,
                )
              end
              if reasoning = @reasoning_content
                content << Crig::Completion::AssistantContent.reasoning(reasoning, Crig::Completion::Issuer.new(issuer))
              end
              content_one_or_many = Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(content)
              Crig::Completion::Message.new(Crig::Completion::Message::Role::Assistant, content_one_or_many)
            in .tool_result?
              text = (@tool_result_content || raise Crig::ProviderError.response("Missing OpenAI tool result content")).as_text
              Crig::Completion::Message.tool_result(@tool_call_id || "", text)
            in .system?
              text = (@system_content || raise Crig::ProviderError.response("Missing OpenAI system content")).first.text
              Crig::Completion::Message.user(text)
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
                      json.array { @reasoning_details.each(&.to_json_value.to_json(json)) }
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

        struct Choice
          include JSON::Serializable

          getter index : Int32
          @[JSON::Field(ignore: true)]
          getter message : Message
          getter logprobs : JSON::Any?
          @[JSON::Field(key: "finish_reason")]
          getter finish_reason : String

          def initialize(@index : Int32, @message : Message, @logprobs : JSON::Any? = nil, @finish_reason : String = "stop")
          end

          def self.from_json_value(value : JSON::Any) : self
            hash = value.as_h
            finish_reason = hash["finish_reason"]?.try(&.as_s?) || ""
            message = Message.apply_tool_call_policy(Message.from_json_value(hash["message"]), finish_reason)
            # Vendor Copilot fronts may omit the choice index and finish reason.
            new(
              hash["index"]?.try(&.as_i?) || 0,
              message,
              hash["logprobs"]?,
              finish_reason,
            )
          end
        end

        struct CompletionResponse
          include JSON::Serializable
          include Crig::Telemetry::ProviderResponseExt(Choice, OpenAIUsage)

          getter id : String
          getter object : String
          getter created : Int64
          getter model : String
          @[JSON::Field(key: "system_fingerprint")]
          getter system_fingerprint : String?
          @[JSON::Field(key: "service_tier")]
          getter service_tier : String?
          @[JSON::Field(ignore: true)]
          getter choices : Array(Choice)
          getter usage : OpenAIUsage?

          def initialize(
            @id : String,
            @object : String,
            @created : Int64,
            @model : String,
            @choices : Array(Choice),
            @usage : OpenAIUsage? = nil,
            @system_fingerprint : String? = nil,
            @service_tier : String? = nil,
          )
          end

          def response_id : String?
            @id
          end

          def response_model_name : String?
            @model
          end

          def output_messages : Array(Choice)
            @choices
          end

          def text_response : String?
            texts = @choices.compact_map do |choice|
              case msg = choice.message
              when Message
                content = msg.assistant_content.map(&.text).reject(&.empty?)
                if refusal = Message.assistant_refusal_fallback(msg.assistant_content, msg.refusal)
                  content << refusal
                end
                content.join('\n')
              end
            end
            joined = texts.join('\n')
            joined.empty? ? nil : joined
          end

          def usage : OpenAIUsage?
            @usage
          end

          def self.from_json_value(value : JSON::Any) : self
            hash = value.as_h
            # Copilot fronts may omit the envelope `object` and `created`.
            new(
              hash["id"].as_s,
              hash["object"]?.try(&.as_s?) || "",
              hash["created"]?.try(&.as_i64?) || 0_i64,
              hash["model"].as_s,
              hash["choices"].as_a.map { |choice| Choice.from_json_value(choice) },
              hash["usage"]?.try { |usage| OpenAIUsage.from_json(usage.to_json) },
              hash["system_fingerprint"]?.try(&.as_s?),
              hash["service_tier"]?.try(&.as_s?),
            )
          end

          def to_completion_response(raw_response : JSON::Any, provider : String = "openai", reliable_reasoning_count : Bool = true) : Crig::Completion::CompletionResponse(JSON::Any)
            choice = @choices.first? || raise Crig::ProviderError.response("Response contained no choices")
            message = choice.message
            unless message.kind.assistant?
              raise Crig::ProviderError.response("Response did not contain a valid message or tool call")
            end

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
            if refusal = Message.assistant_refusal_fallback(message.assistant_content, message.refusal)
              content << Crig::Completion::AssistantContent.text(refusal)
            end
            message.tool_calls.each do |tool_call|
              content << Crig::Completion::AssistantContent.tool_call(
                tool_call.id,
                tool_call.function.name,
                tool_call.function.arguments,
              )
            end

            if content.empty?
              raise Crig::ProviderError.response("Response contained no message or tool call (empty)")
            end

            Crig::Completion::CompletionResponse(JSON::Any).new(
              Crig::OneOrMany(Crig::Completion::AssistantContent).many(content),
              @usage.try(&.to_crig_usage(reliable_reasoning_count)) || Crig::Completion::Usage.new,
              raw_response,
              response_id: @id,
              model: @model,
              finish_reason: choice.finish_reason.try { |reason| Crig::Completion::FinishReason.from_wire(reason) },
              provider: provider,
            )
          end
        end

        struct OpenAIRequestParams
          getter model : String
          getter request : Crig::Completion::Request::CompletionRequest
          getter? strict_tools : Bool
          getter? tool_result_array_content : Bool
          getter? supports_image_tool_results : Bool
          # Whether `output_schema` maps to `response_format`.
          getter? supports_response_format : Bool
          # Whether `response_format` rides beside advertised tools before any
          # tool result. When false, the format is deferred until a tool result
          # exists, so it never suppresses tool calls.
          getter? response_format_with_tools : Bool
          # The dialect's gateway name, which owns the reasoning it decodes and
          # replays (upstream #2580).
          getter gateway : String
          # Whether the dialect relays reasoning from the model's upstream
          # family, as a gateway does (upstream #2580).
          getter? upstream_reasoning_issuer : Bool
          # Whether `tools`/`tool_choice` reach the provider at all.
          getter? supports_tools : Bool
          # Whether a reasoning block replays as structured `reasoning_details`
          # entries rather than folded display text (upstream #2538).
          getter? reasoning_details : Bool

          def initialize(
            @model : String,
            @request : Crig::Completion::Request::CompletionRequest,
            @strict_tools : Bool = false,
            @tool_result_array_content : Bool = false,
            @supports_image_tool_results : Bool = false,
            @supports_response_format : Bool = true,
            @response_format_with_tools : Bool = false,
            @gateway : String = Crig::Providers::OpenAI::ISSUER,
            @upstream_reasoning_issuer : Bool = false,
            @supports_tools : Bool = true,
            @reasoning_details : Bool = false,
          )
          end

          # The issuers the request replays: the dialect's own, or for a gateway
          # the requested model's upstream family plus its own stamp. A
          # per-request model override decides the family.
          def replay_issuers : Array(String)
            Crig::Providers::OpenAI::Wire.replay_reasoning_issuers(
              @gateway,
              @request.model || @model,
              @upstream_reasoning_issuer,
            )
          end
        end

        struct CompletionRequest
          include Crig::Telemetry::ProviderRequestExt(Message)

          getter model : String
          getter messages : Array(Message)
          getter tools : Array(ToolDefinition)
          getter tool_choice : ToolChoice?
          getter temperature : Float64?
          getter max_tokens : Int64?
          getter additional_params : JSON::Any?

          def initialize(
            @model : String,
            @messages : Array(Message),
            @tools : Array(ToolDefinition) = [] of ToolDefinition,
            @tool_choice : ToolChoice? = nil,
            @temperature : Float64? = nil,
            @max_tokens : Int64? = nil,
            @additional_params : JSON::Any? = nil,
          )
          end

          # The Chat `tool_choice`, or nil when no tool is advertised: the wire
          # refuses a choice beside an empty `tools` (upstream #2613).
          private def self.tool_choice_from(request_choice : Crig::Completion::ToolChoice?, tools : Array(ToolDefinition), raw_tools_present : Bool = false) : ToolChoice?
            return if tools.empty? && !raw_tools_present

            request_choice.try do |choice|
              case choice.kind
              in .auto?     then ToolChoice.auto
              in .none?     then ToolChoice.none
              in .required? then ToolChoice.required
              in .specific?
                # A provider on this wire forces exactly one function by name;
                # a caller naming several has no single spelling.
                names = choice.function_names
                unless names.size == 1
                  raise Crig::EncodeError.request(
                    "Provider only supports forcing exactly one specific tool"
                  )
                end
                ToolChoice.function(names.first)
              end
            end
          end

          # Split `additional_params.tools` by shape: function entries join
          # `tools`, every other entry stays under `tools` for the dialect's
          # rewrite. The caller's params are not mutated.
          private def self.merge_function_tools(
            additional_params : JSON::Any?,
            tools : Array(ToolDefinition),
            supports_tools : Bool,
          ) : JSON::Any?
            return additional_params unless supports_tools

            object = additional_params.try(&.as_h?)
            return additional_params unless object
            return additional_params unless object.has_key?("tools")

            raw = object["tools"]
            entries = raw.as_a? || raise Crig::EncodeError.request(
              "Invalid OpenAI Chat Completions `additional_params.tools` payload: expected an array"
            )

            remaining = [] of JSON::Any
            entries.each do |entry|
              if entry["type"]?.try(&.as_s?) == "function"
                tools << function_tool(entry)
              else
                remaining << entry
              end
            end

            stripped = object.dup
            if remaining.empty?
              stripped.delete("tools")
            else
              stripped["tools"] = JSON::Any.new(remaining)
            end
            Crig::Completion::AdditionalParams.normalize(JSON::Any.new(stripped))
          end

          # One `{"type":"function","function":…}` entry from
          # `additional_params.tools` as the typed definition it names.
          private def self.function_tool(entry : JSON::Any) : ToolDefinition
            function = entry["function"]?.try(&.as_h?) || raise invalid_function_tool
            name = function["name"]?.try(&.as_s?) || raise invalid_function_tool
            description = function["description"]?.try(&.as_s?) || ""
            parameters = function["parameters"]? || JSON.parse(%({"type":"object","properties":{}}))
            strict = function["strict"]?.try(&.as_bool?)
            ToolDefinition.new(FunctionDefinition.new(name, description, parameters, strict))
          end

          private def self.invalid_function_tool : Crig::EncodeError
            Crig::EncodeError.request(
              "Invalid function tool in OpenAI Chat Completions `additional_params.tools`: " \
              "a function entry requires a name and an object `function`"
            )
          end

          # The `response_format` block merged into the request's additional
          # params, or `additional_params` unchanged when the schema is absent,
          # unsupported, or deferred until a tool result exists (upstream #2613).
          private def self.response_format_params(
            additional_params : JSON::Any?,
            output_schema : JSON::Any?,
            params : OpenAIRequestParams,
            has_tools : Bool,
            history_has_tool_result : Bool,
          ) : JSON::Any?
            return additional_params unless output_schema
            return additional_params unless params.supports_response_format?
            return additional_params if has_tools && !params.response_format_with_tools? && !history_has_tool_result

            schema = OpenAI.sanitize_schema(output_schema)
            response_format = OpenAI.build_json_any do |json|
              json.object do
                json.field "response_format" do
                  json.object do
                    json.field "type", "json_schema"
                    json.field "json_schema" do
                      json.object do
                        json.field "name", output_schema["title"]?.try(&.as_s?) || "response_schema"
                        json.field "strict", true
                        json.field "schema" do
                          schema.to_json(json)
                        end
                      end
                    end
                  end
                end
              end
            end
            if existing = additional_params
              JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(existing.as_h, response_format.as_h).to_json)
            else
              response_format
            end
          end

          def self.from_openai_request_params(params : OpenAIRequestParams) : self
            # Only reasoning this dialect's issuers accept is replayed here.
            issuers = params.replay_issuers
            request = params.request.replayable_to(issuers.map { |name| Crig::Completion::Issuer.new(name) })
            partial_history = request.chat_history.to_a
            # Document context lands after any leading system messages
            # (upstream #2613).
            if docs = request.normalized_documents
              insert_at = partial_history.index { |message| !message.role.system? } || partial_history.size
              partial_history.insert(insert_at, docs)
            end

            full_history = [] of Message
            if preamble = request.preamble
              full_history << Message.system(preamble)
            end

            # Every call and result of the request spells its id the wire's own
            # way (upstream `message_with_tool_ids`, #2617): a provider's id as
            # it is, an id rig issued as a request-local alias no provider id of
            # this request uses, so the same history always encodes the same.
            tool_ids = Crig::Providers::Internal::WireIds.new(partial_history)

            partial_history.each_with_index do |message, position|
              converted = Message.from_core_message(
                message,
                params.tool_result_array_content?,
                params.supports_image_tool_results?,
                issuers,
                params.reasoning_details?,
              )
              Message.assign_wire_tool_ids(converted, tool_ids.spellings(position), position)
              converted.each { |item| full_history << item }
            end

            raise Crig::EncodeError.request("OpenAI Chat Completions request has no provider-compatible messages after conversion") if full_history.empty?

            from_converted_history(params, request, full_history, full_history.any?(&.kind.tool_result?))
          end

          # Shared tool/schema body construction after history has one encoder.
          # The native Chat path supplies its JSON history directly to to_body.
          def self.from_converted_history(params : OpenAIRequestParams, request : Crig::Completion::Request::CompletionRequest, full_history : Array(Message), history_has_tool_result : Bool, *, native_tools : Bool = false, ignore_additional_params : Bool = false) : self
            raw_params = ignore_additional_params ? nil : request.additional_params
            # Pinned native Chat::base takes tools from the dialect capability.
            # The model-name guard belongs only to the old typed request API.
            OpenAI.refuse_tools_on_reasoning_chat!(params.model, request.tools, raw_params) unless native_tools

            tools = if params.supports_tools?
                      request.tools.map do |tool|
                        definition = ToolDefinition.from_tool(tool)
                        params.strict_tools? ? definition.with_strict : definition
                      end
                    else
                      [] of ToolDefinition
                    end

            # Native wires append every passthrough tool unchanged. The typed
            # compatibility path retains its older split-by-shape conversion.
            additional_params = if native_tools
                                  Wire::Chat::PassthroughTools.merge(raw_params, tools)
                                else
                                  merge_function_tools(raw_params, tools, params.supports_tools?)
                                end
            raw_tools_present = native_tools && !!additional_params.try(&.["tools"]?).try(&.as_a?).try { |entries| !entries.empty? }
            tool_choice = params.supports_tools? ? tool_choice_from(request.tool_choice, tools, raw_tools_present) : nil

            # Defer `response_format` until a tool result exists unless the
            # dialect supports both at once (upstream #2613).
            additional_params = response_format_params(
              additional_params,
              request.output_schema,
              params,
              !tools.empty? || raw_tools_present,
              history_has_tool_result,
            )

            new(
              request.model || params.model,
              full_history,
              tools,
              tool_choice,
              request.temperature,
              request.max_tokens.try(&.to_i64),
              additional_params,
            )
          end

          def to_json_value : JSON::Any
            to_body(Crig::Providers::OpenAI.openai_reasoning_model?(@model))
          end

          # The wire's request body. The dialect, not the model alone, decides
          # whether the cap takes the modern spelling (upstream
          # `OpenAI::Chat::request_body(&typed, modern_output_cap)`).
          def to_body(modern_output_cap : Bool, messages : JSON::Any? = nil) : JSON::Any
            payload = OpenAI.build_json_any do |json|
              json.object do
                json.field "model", @model
                json.field "messages" do
                  json.array do
                    if messages
                      messages.as_a.each(&.to_json(json))
                    else
                      @messages.each(&.to_json_value.to_json(json))
                    end
                  end
                end
                unless @tools.empty?
                  json.field "tools" do
                    json.array do
                      @tools.each(&.to_json_value.to_json(json))
                    end
                  end
                end
                if tool_choice = @tool_choice
                  json.field "tool_choice", tool_choice.to_wire
                end
                json.field "temperature", @temperature unless @temperature.nil?
                json.field "max_tokens", @max_tokens unless @max_tokens.nil?
              end
            end
            merged = if additional_params = @additional_params
                       JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(payload.as_h, additional_params.as_h).to_json)
                     else
                       payload
                     end
            modern_output_cap ? Crig::Providers::OpenAI.rename_output_cap(merged) : merged
          end
        end
      end

      module Chat
        module Streaming
          struct Function
            include JSON::Serializable

            getter name : String?
            getter arguments : String?

            def initialize(@name : String? = nil, @arguments : String? = nil)
            end
          end

          struct ToolCall
            include JSON::Serializable

            getter index : Int32
            getter id : String?
            getter function : Function

            def initialize(@index : Int32, @id : String? = nil, @function : Function = Function.new)
            end

            def initialize(pull : JSON::PullParser)
              idx = 0
              fid : String? = nil
              func = Function.new
              pull.read_object do |key|
                case key
                when "index"
                  idx = pull.read_int.to_i
                when "id"
                  fid = pull.read_string_or_null
                when "function"
                  if pull.kind.null?
                    pull.read_null
                  else
                    func = Function.new(pull)
                  end
                else
                  pull.skip
                end
              end
              @index = idx
              @id = fid
              @function = func
            end

            # Whether this fragment names a tool.
            def has_nonempty_name? : Bool
              name = function.name
              !!name && !name.empty?
            end

            # Whether this one fragment opens a whole call: the shape
            # llama.cpp-based servers emit.
            def starts_new_tool_call? : Bool
              has_nonempty_name? && !!(function.arguments.nil? || function.arguments.try(&.empty?))
            end

            # Whether this fragment belongs to a different call than the one
            # open at its index (upstream #2617). Some gateways stream two
            # distinct calls under one `index`: a new id plus either a
            # different name or an argument-less opening fragment is a second
            # call; anything else continues the call already open.
            def evicts?(existing_id : String, existing_name : String) : Bool
              return false if existing_id.empty? || existing_name.empty?

              new_id = id
              return false if new_id.nil? || new_id.empty? || existing_id == new_id
              return false unless has_nonempty_name?

              existing_name != function.name.as(String) || starts_new_tool_call?
            end
          end

          struct Delta
            include JSON::Serializable

            getter content : String?
            getter refusal : String?
            @[JSON::Field(key: "reasoning_content")]
            getter reasoning_content : String?
            @[JSON::Field(ignore: true)]
            getter tool_calls : Array(ToolCall)
            # Structured reasoning details a gateway forwards from its
            # upstream (upstream `ReasoningDetails`).
            @[JSON::Field(ignore: true)]
            getter reasoning_details : Array(Wire::Chat::ReasoningDetail)

            def initialize(
              @content : String? = nil,
              @refusal : String? = nil,
              @reasoning_content : String? = nil,
              @tool_calls : Array(ToolCall) = [] of ToolCall,
              @reasoning_details : Array(Wire::Chat::ReasoningDetail) = [] of Wire::Chat::ReasoningDetail,
            )
            end

            # Chat Completions emits structured-output refusal text beside a
            # null content delta. A real content delta remains authoritative;
            # an empty opening refusal is a no-op frame.
            def visible_text : String?
              if content = @content
                return content unless content.empty?
              end

              @refusal.try { |value| value.empty? ? @content : value } || @content
            end

            def self.from_json_value(value : JSON::Any) : self
              hash = value.as_h
              new(
                hash["content"]?.try(&.as_s?),
                hash["refusal"]?.try(&.as_s?),
                hash["reasoning_content"]?.try(&.as_s?) || hash["reasoning"]?.try(&.as_s?),
                hash["tool_calls"]?.try(&.as_a?).try(&.map { |entry| ToolCall.from_json(entry.to_json) }) || [] of ToolCall,
                hash["reasoning_details"]?.try(&.as_a?).try { |raw| Wire::Chat::ReasoningDetail.details(raw) } || [] of Wire::Chat::ReasoningDetail,
              )
            end
          end

          struct FinishReason
            enum Kind
              ToolCalls
              Stop
              ContentFilter
              Length
              Other
            end

            getter kind : Kind
            getter value : String

            def initialize(@kind : Kind, @value : String)
            end

            def self.from_string(value : String) : self
              case value
              when "tool_calls"
                new(Kind::ToolCalls, value)
              when "stop"
                new(Kind::Stop, value)
              when "content_filter"
                new(Kind::ContentFilter, value)
              when "length"
                new(Kind::Length, value)
              else
                new(Kind::Other, value)
              end
            end

            def tool_calls? : Bool
              @kind.tool_calls?
            end
          end

          struct Choice
            getter delta : Delta
            getter finish_reason : FinishReason?

            def initialize(@delta : Delta, @finish_reason : FinishReason? = nil)
            end

            def self.from_json_value(value : JSON::Any) : self
              hash = value.as_h
              new(
                Delta.from_json_value(hash["delta"]),
                hash["finish_reason"]?.try(&.as_s?).try { |reason| FinishReason.from_string(reason) },
              )
            end
          end

          struct CompletionChunk
            getter choices : Array(Choice)
            getter usage : OpenAIUsage?

            def initialize(@choices : Array(Choice), @usage : OpenAIUsage? = nil)
            end

            def self.from_json_value(value : JSON::Any) : self
              hash = value.as_h
              new(
                hash["choices"]?.try(&.as_a?).try(&.map { |entry| Choice.from_json_value(entry) }) || [] of Choice,
                hash["usage"]?.try(&.as_h?).try { |usage| OpenAIUsage.from_json(usage.to_json) },
              )
            end
          end

          struct CompletionResponse
            include JSON::Serializable
            include Crig::Completion::GetTokenUsage

            getter usage : OpenAIUsage

            def initialize(@usage : OpenAIUsage = OpenAIUsage.new)
            end

            def token_usage : Crig::Completion::Usage?
              @usage.to_crig_usage
            end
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

        # A streamed turn goes through the same wire as a unary one
        # (upstream #2538): the wire decodes the event stream into typed
        # events, and `WireChoices` presents them as the legacy choice
        # sequence, with the folded turn as the terminal record.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end
      end

      struct CompletionsClient
        include Crig::CompletionClient(Crig::Providers::OpenAI::CompletionModel)
      end

      module Chat
        # Telemetry trait implementations

        struct CompletionResponse
          include Crig::Telemetry::ProviderResponseExt(Chat::Choice, OpenAIUsage)

          def response_id : String?
            @id
          end

          def response_model_name : String?
            @model
          end

          def output_messages : Array(Chat::Choice)
            @choices
          end

          def text_response : String?
            texts = @choices.compact_map do |choice|
              case msg = choice.message
              when Chat::Message
                content = msg.assistant_content.map(&.text).reject(&.empty?)
                if refusal = Chat::Message.assistant_refusal_fallback(msg.assistant_content, msg.refusal)
                  content << refusal
                end
                content.join('\n')
              end
            end
            joined = texts.join('\n')
            joined.empty? ? nil : joined
          end

          def usage : OpenAIUsage?
            @usage
          end
        end

        struct CompletionRequest
          include Crig::Telemetry::ProviderRequestExt(Chat::Message)

          def input_messages : Array(Chat::Message)
            @messages
          end

          def system_prompt : String?
            first = @messages.first?
            return unless first
            return unless first.kind.system?
            first.system_content.try(&.first.try(&.text))
          end

          def model_name : String
            @model
          end

          def prompt : String?
            last = @messages.last?
            return unless last
            return unless last.kind.user?
            last.user_content.try(&.first.try do |content|
              case content.kind
              in .text? then content.text
              end
            end)
          end
        end
      end
    end
  end
end
