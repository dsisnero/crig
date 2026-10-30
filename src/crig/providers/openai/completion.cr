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
          raise Crig::Completion::CompletionError.new(
            "#{model} cannot call function tools on Chat Completions: it takes them there only " \
            "at reasoning_effort \"none\", which it does not support. Use the Responses wire.",
            Crig::Completion::CompletionError::Kind::RequestError)
        end

        effort_none = additional_params.try { |params| params["reasoning_effort"]?.try(&.as_s?) } == "none"
        if !effort_none && TOOLS_ONLY_WITHOUT_REASONING.any? { |id| model_matches?(model, id) }
          raise Crig::Completion::CompletionError.new(
            "#{model} calls function tools on Chat Completions only at reasoning_effort \"none\": " \
            "send `\"reasoning_effort\": \"none\"` in additional_params, or use the Responses wire.",
            Crig::Completion::CompletionError::Kind::RequestError)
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
          getter reasoning_tokens : Int32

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

        struct UserContent
          enum Kind
            Text
            Image
            Audio
            File
          end

          getter kind : Kind
          getter text : String?
          getter image_url : ImageUrl?
          getter input_audio : InputAudio?
          getter file : FileData?

          def initialize(
            @kind : Kind,
            @text : String? = nil,
            @image_url : ImageUrl? = nil,
            @input_audio : InputAudio? = nil,
            @file : FileData? = nil,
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
                  image = @image_url || raise Crig::Completion::CompletionError.new("Missing OpenAI image content")
                  json.field "type", "image_url"
                  json.field "image_url" do
                    image.to_json(json)
                  end
                in .audio?
                  audio = @input_audio || raise Crig::Completion::CompletionError.new("Missing OpenAI input audio content")
                  json.field "type", "input_audio"
                  json.field "input_audio" do
                    audio.to_json(json)
                  end
                in .file?
                  file = @file || raise Crig::Completion::CompletionError.new("Missing OpenAI file content")
                  json.field "type", "file"
                  json.field "file" do
                    file.to_json(json)
                  end
                end
              end
            end
          end
        end

        struct ToolResultContent
          include JSON::Serializable

          @[JSON::Field(key: "type")]
          getter type : ToolResultContentType = ToolResultContentType::Text
          @[JSON::Field(emit_null: false)]
          getter text : String?
          @[JSON::Field(key: "image_url", emit_null: false)]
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
              (@array_value || [] of ToolResultContent).map { |part| part.text || "" }.join('\n')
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
            new(FunctionDefinition.new(tool.name, tool.description, tool.parameters))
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
          # Structured reasoning details a gateway forwards from its upstream,
          # kept raw for the wire to model. Read-only here: the replay shape
          # this message serializes is unchanged (upstream #2538).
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

          def self.assistant(content : Array(AssistantContent), tool_calls : Array(ToolCall) = [] of ToolCall, refusal : String? = nil, audio : AudioAssistant? = nil, name : String? = nil, reasoning_content : String? = nil) : self
            new(Kind::Assistant, assistant_content: content, tool_calls: tool_calls, refusal: refusal, audio: audio, name: name, reasoning_content: reasoning_content)
          end

          def self.tool_result(tool_call_id : String, content : ToolResultContentValue) : self
            new(Kind::ToolResult, tool_call_id: tool_call_id, tool_result_content: content)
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
                reasoning_details: hash["reasoning_details"]?.try(&.as_a?) || [] of JSON::Any,
              )
            when "tool"
              content = parse_tool_result_content(hash["content"])
              new(Kind::ToolResult, tool_call_id: hash["tool_call_id"].as_s, tool_result_content: content)
            else
              raise Crig::Completion::CompletionError.new("Unsupported OpenAI message role: #{hash["role"].as_s}")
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
                  raise Crig::Completion::CompletionError.new("OpenAI tool call arguments are not valid JSON")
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
              image.data.string_value || raise Crig::Completion::CompletionError.new("OpenAI tool-result image URL is missing")
            in .base64?
              media_type = image.media_type || raise Crig::Completion::CompletionError.new(
                "a base64 image in a tool result needs a media type to build its data URI")
              data = image.data.string_value || raise Crig::Completion::CompletionError.new("OpenAI tool-result base64 image is missing")
              "data:#{Crig::Completion::MimeType.image_to_mime_type(media_type)};base64,#{data}"
            in .raw?
              raise Crig::Completion::CompletionError.new("raw image bytes are not supported in a tool result; encode as base64 first")
            in .file_id?
              raise Crig::Completion::CompletionError.new("a provider-side file id is not supported in a tool result on this surface; use a URL or base64")
            in .string?, .unknown?
              raise Crig::Completion::CompletionError.new("this image carries no usable source; use a URL or base64")
            end
          end

          # The `file` part a PDF or provider file-id document becomes, or a
          # literal text part for a non-PDF document (upstream #2613).
          private def self.document_user_content(document : Crig::Completion::Document) : UserContent
            data = document.data
            if data.kind.file_id?
              return UserContent.file(FileData.new(file_id: data.string_value))
            end
            if document.media_type == Crig::Completion::DocumentMediaType::PDF
              unless data.kind.base64?
                raise Crig::Completion::CompletionError.new("A PDF document must be base64 or a provider file id")
              end
              return UserContent.file(FileData.new(
                file_data: "data:application/pdf;base64,#{data.string_value || ""}",
                filename: "document.pdf",
              ))
            end
            case data.kind
            in .base64?, .string?
              UserContent.text(data.string_value || raise Crig::Completion::CompletionError.new("Document text is missing"))
            in .url?, .raw?, .unknown?
              raise Crig::Completion::CompletionError.new("Documents must be base64 or a string")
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
                  image = user_content.image || raise Crig::Completion::CompletionError.new("Missing image content")
                  case image.data.kind
                  in .url?
                    url = image.data.string_value || raise Crig::Completion::CompletionError.new("OpenAI image URL is missing")
                    pending_user_content << UserContent.image(url, image.detail.try(&.to_s.downcase) || "auto")
                  in .base64?
                    media_type = image.media_type.try { |value| Crig::Completion::MimeType.image_to_mime_type(value) } ||
                                 raise Crig::Completion::CompletionError.new("OpenAI Image URI must have media type")
                    detail = image.detail || Crig::Completion::ImageDetail::Auto
                    data = image.data.string_value || raise Crig::Completion::CompletionError.new("OpenAI base64 image is missing")
                    pending_user_content << UserContent.image("data:#{media_type};base64,#{data}", detail.to_s.downcase)
                  in .raw?, .string?, .file_id?, .unknown?
                    raise Crig::Completion::CompletionError.new("Unsupported document type: #{image.data.kind}")
                  end
                in .document?
                  document = user_content.document || raise Crig::Completion::CompletionError.new("Missing document content")
                  pending_user_content << document_user_content(document)
                in .audio?
                  audio = user_content.audio || raise Crig::Completion::CompletionError.new("Missing audio content")
                  case audio.data.kind
                  in .base64?
                    data = audio.data.string_value || raise Crig::Completion::CompletionError.new("OpenAI audio data is missing")
                    pending_user_content << UserContent.audio(
                      data,
                      Crig::Completion::MimeType.audio_to_mime_type(audio.media_type || Crig::Completion::AudioMediaType::MP3).sub("audio/", ""),
                    )
                  in .url?, .raw?, .file_id?, .unknown?, .string?
                    raise Crig::Completion::CompletionError.new("URLs are not supported for audio")
                  end
                in .tool_result?
                  tool_result = user_content.tool_result || raise Crig::Completion::CompletionError.new("Missing tool result content")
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
                        raise Crig::Completion::CompletionError.invalid_request(
                          "this provider does not accept an image in a tool result. " \
                          "Official OpenAI refuses it on Chat Completions (and the GPT-5 " \
                          "family accepts the request while ignoring the image); use the " \
                          "Responses API, which carries images in `function_call_output`, " \
                          "or a server that sets `SUPPORTS_IMAGE_TOOL_RESULTS` " \
                          "(llama.cpp does)",
                        )
                      end
                    else
                      raise Crig::Completion::CompletionError.new("OpenAI tool-result content carries no usable value")
                    end
                  end
                  # An image cannot be flattened to a string, so array form is
                  # forced regardless of `tool_result_array_content`.
                  content_value = if parts.any?(&.has_image?) || tool_result_array_content
                                    ToolResultContentValue.from_parts(parts)
                                  else
                                    ToolResultContentValue.from_string(parts.map { |part| part.text || "" }.join('\n'))
                                  end
                  messages << self.tool_result(tool_result.wire_call_id, content_value)
                in .video?
                  raise Crig::Completion::CompletionError.new("Video is in unsupported format")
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

              message.content.each do |entry|
                next unless assistant_content = entry.as?(Crig::Completion::AssistantContent)
                case assistant_content.kind
                in .text?
                  text = assistant_content.text || raise Crig::Completion::CompletionError.new("Missing assistant text content")
                  text_content << AssistantContent.text(text.text)
                in .tool_call?
                  tool_call = assistant_content.tool_call || raise Crig::Completion::CompletionError.new("Missing assistant tool call content")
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

                  reasoning = assistant_content.reasoning || raise Crig::Completion::CompletionError.new("Missing assistant reasoning content")
                  display_text = reasoning.display_text
                  reasoning_parts << display_text unless display_text.empty?
                in .image?
                  raise Crig::Completion::CompletionError.new("The OpenAI Completions API doesn't support image content in assistant messages!")
                end
              end

              return [] of self if text_content.empty? && tool_calls.empty?
              reasoning_content = reasoning_parts.empty? ? nil : reasoning_parts.join('\n')
              [assistant(text_content, tool_calls, reasoning_content: reasoning_content)]
            end
          end

          # ameba:enable Metrics/CyclomaticComplexity

          def to_core_message(issuer : String = Crig::Providers::OpenAI::ISSUER) : Crig::Completion::Message # ameba:disable Metrics/CyclomaticComplexity
            case @kind
            in .user?
              user_content = (@user_content || raise Crig::Completion::CompletionError.new("Response did not contain a valid user message")).map do |content|
                case content.kind
                in .text?
                  Crig::Completion::UserContent.text(content.text || "")
                in .image?
                  image = content.image_url || raise Crig::Completion::CompletionError.new("Missing OpenAI image content")
                  detail = Crig::Completion::ImageDetail.parse?(image.detail.capitalize) || Crig::Completion::ImageDetail::Auto
                  Crig::Completion::UserContent.image_url(image.url, nil, detail)
                in .audio?
                  audio = content.input_audio || raise Crig::Completion::CompletionError.new("Missing OpenAI audio content")
                  media_type = Crig::Completion::AudioMediaType.parse?(audio.format.upcase) || Crig::Completion::AudioMediaType::MP3
                  Crig::Completion::UserContent.audio(audio.data, media_type)
                in .file?
                  file = content.file || raise Crig::Completion::CompletionError.new("Missing OpenAI file content")
                  if file_id = file.file_id
                    Crig::Completion::UserContent.document_file_id(file_id)
                  elsif data = file.file_data
                    Crig::Completion::UserContent.document(data, Crig::Completion::DocumentMediaType::PDF)
                  else
                    raise Crig::Completion::CompletionError.new("OpenAI file content carries neither file_data nor file_id")
                  end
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
              text = (@tool_result_content || raise Crig::Completion::CompletionError.new("Missing OpenAI tool result content")).as_text
              Crig::Completion::Message.tool_result(@tool_call_id || "", text)
            in .system?
              text = (@system_content || raise Crig::Completion::CompletionError.new("Missing OpenAI system content")).first.text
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
                    content = @system_content || raise Crig::Completion::CompletionError.new("Missing OpenAI system content")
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
                    content = @user_content || raise Crig::Completion::CompletionError.new("Missing OpenAI user content")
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
                end
              end
            in .tool_result?
              OpenAI.build_json_any do |json|
                json.object do
                  json.field "role", "tool"
                  json.field "tool_call_id", @tool_call_id
                  json.field "content" do
                    (@tool_result_content || raise Crig::Completion::CompletionError.new("Missing OpenAI tool result content")).to_json_value.to_json(json)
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
            else
              raise Crig::Completion::CompletionError.new("Unsupported OpenAI user content type: #{hash["type"].as_s}")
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
                  raise Crig::Completion::CompletionError.new("Unsupported OpenAI assistant content type: #{hash["type"].as_s}")
                end
              end
            end
          end

          private def self.parse_tool_call(value : JSON::Any) : ToolCall
            hash = value.as_h
            type = hash["type"]?.try(&.as_s?) || "function"
            unless type == "function"
              raise Crig::Completion::CompletionError.new("Unsupported OpenAI tool call type: #{type}")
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
            choice = @choices.first? || raise Crig::Completion::CompletionError.new("Response contained no choices")
            message = choice.message
            unless message.kind.assistant?
              raise Crig::Completion::CompletionError.new("Response did not contain a valid message or tool call")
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
              raise Crig::Completion::CompletionError.new("Response contained no message or tool call (empty)")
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
          private def self.tool_choice_from(request_choice : Crig::Completion::ToolChoice?, tools : Array(ToolDefinition)) : ToolChoice?
            return if tools.empty?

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
                  raise Crig::Completion::CompletionError.invalid_request(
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
            entries = raw.as_a? || raise Crig::Completion::CompletionError.invalid_request(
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

          private def self.invalid_function_tool : Crig::Completion::CompletionError
            Crig::Completion::CompletionError.invalid_request(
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
            tools : Array(ToolDefinition),
            history_has_tool_result : Bool,
          ) : JSON::Any?
            return additional_params unless output_schema
            return additional_params unless params.supports_response_format?
            return additional_params unless params.response_format_with_tools? || tools.empty? || history_has_tool_result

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

            partial_history.each do |message|
              converted = Message.from_core_message(
                message,
                params.tool_result_array_content?,
                params.supports_image_tool_results?,
                issuers,
              )
              converted.each { |item| full_history << item }
            end

            raise Crig::Completion::CompletionError.new("OpenAI Chat Completions request has no provider-compatible messages after conversion") if full_history.empty?

            OpenAI.refuse_tools_on_reasoning_chat!(params.model, request.tools, request.additional_params)

            tools = if params.supports_tools?
                      request.tools.map do |tool|
                        definition = ToolDefinition.from_tool(tool)
                        params.strict_tools? ? definition.with_strict : definition
                      end
                    else
                      [] of ToolDefinition
                    end

            # A mixed `additional_params.tools` array splits by shape:
            # function tools merge into the typed array (left in the
            # flattened params they would replace it at serialization), while
            # native entries stay behind for the dialect's own rewrite
            # (upstream #1890).
            additional_params = merge_function_tools(
              request.additional_params,
              tools,
              params.supports_tools?,
            )

            # The wire refuses a `tool_choice` beside an empty `tools`.
            tool_choice = tool_choice_from(request.tool_choice, tools)

            # Defer `response_format` until a tool result exists unless the
            # dialect supports both at once (upstream #2613).
            history_has_tool_result = full_history.any?(&.kind.tool_result?)
            additional_params = response_format_params(
              additional_params,
              request.output_schema,
              params,
              tools,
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
          def to_body(modern_output_cap : Bool) : JSON::Any
            payload = OpenAI.build_json_any do |json|
              json.object do
                json.field "model", @model
                json.field "messages" do
                  json.array do
                    @messages.each(&.to_json_value.to_json(json))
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
            # upstream, kept raw for the wire to model.
            @[JSON::Field(ignore: true)]
            getter reasoning_details : Array(JSON::Any)

            def initialize(
              @content : String? = nil,
              @refusal : String? = nil,
              @reasoning_content : String? = nil,
              @tool_calls : Array(ToolCall) = [] of ToolCall,
              @reasoning_details : Array(JSON::Any) = [] of JSON::Any,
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
                hash["reasoning_details"]?.try(&.as_a?) || [] of JSON::Any,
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
        getter? supports_image_tool_results : Bool
        getter? supports_response_format : Bool
        getter? response_format_with_tools : Bool

        def initialize(
          @client : CompletionsClient,
          @model : String,
          @strict_tools : Bool = false,
          @tool_result_array_content : Bool = false,
          @supports_image_tool_results : Bool = false,
          @supports_response_format : Bool = true,
          @response_format_with_tools : Bool = false,
        )
        end

        def self.with_model(client : CompletionsClient, model : String) : self
          new(client, model)
        end

        def with_model(model : String) : self
          self.class.new(@client, model, @strict_tools, @tool_result_array_content, @supports_image_tool_results, @supports_response_format, @response_format_with_tools)
        end

        def with_strict_tools : self
          self.class.new(@client, @model, true, @tool_result_array_content, @supports_image_tool_results, @supports_response_format, @response_format_with_tools)
        end

        def with_tool_result_array_content : self
          self.class.new(@client, @model, @strict_tools, true, @supports_image_tool_results, @supports_response_format, @response_format_with_tools)
        end

        # Declare that the endpoint carries images in `role:"tool"` messages
        # (llama.cpp does; official OpenAI Chat Completions does not).
        def with_supports_image_tool_results : self
          self.class.new(@client, @model, @strict_tools, @tool_result_array_content, true, @supports_response_format, @response_format_with_tools)
        end

        def composes_native_output_with_tools? : Bool
          true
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
          span = Crig::Span.chat_span("openai", @model, request.preamble, nil)

          response = wire_model.call(request)

          span.record_response_metadata(WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        # This model as the Chat wire and its transport. The wire names the
        # endpoint path; the client owns the host, so the transport resolves
        # the request's target against the base URL's origin (the base may
        # carry a `/v1` prefix the path already repeats).
        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.new(
            output_cap: Crig::Providers::OpenAI::Wire::Chat::OutputCap::OpenAiReasoningFamilies,
            supports_image_tool_results: @supports_image_tool_results,
            supports_response_format: @supports_response_format,
            response_format_with_tools: @response_format_with_tools,
          )
          wire = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
            provider: "openai",
            model: @model,
            base_url: @client.base_url,
            quirks: quirks,
            strict_tools: @strict_tools,
            tool_result_array_content: @tool_result_array_content,
            headers: {"Authorization" => "Bearer #{@client.api_key.token}"},
            request_id_header: "x-request-id",
          )
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(origin_of(@client.base_url))
            ),
          )
        end

        private def origin_of(url : String) : String
          uri = URI.parse(url)
          host = "#{uri.scheme}://#{uri.host}"
          port = uri.port
          default = uri.scheme == "https" ? 443 : 80
          port && port != default ? "#{host}:#{port}" : host
        end

        # The span records the identity a wire's folded response carries; the
        # legacy typed payload exposed the same two fields.
        private struct WireResponseMetadata
          def initialize(@response : Crig::Completion::CompletionResponse(JSON::Any))
          end

          def get_response_id : String? # ameba:disable Naming/AccessorMethodName
            @response.response_id
          end

          def get_response_model_name : String? # ameba:disable Naming/AccessorMethodName
            @response.model
          end
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          payload = build_request_payload(request)
          payload = Crig::Providers::OpenAI.merge_json_hashes(
            payload,
            {
              "stream"         => JSON::Any.new(true),
              "stream_options" => JSON.parse(%({"include_usage":true})),
            }
          )
          response = @client.post_json(
            "/chat/completions",
            payload.to_json,
            {"Accept" => "text/event-stream"}
          )
          text = response.body

          if response.status_code >= 400
            raise Crig::Completion::CompletionError
              .from_http_response_with_request_id(response.status_code, text, response.headers["x-request-id"]?)
              .with_response_headers(response.headers)
          end

          raw_choices = parse_streaming_choices(text)
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse).stream_raw_choices(
            raw_choices,
            parse_stream_final(text),
          )
        end

        private def parse_completion_response(body : JSON::Any) : Crig::Completion::CompletionResponse(JSON::Any)
          Chat::CompletionResponse.from_json_value(body).to_completion_response(body)
        end

        # ameba:disable Metrics/CyclomaticComplexity
        private def parse_streaming_choices(text : String) : Array(Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse))
          raw_choices = [] of Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse)
          tool_calls = {} of Int32 => {String, String, String}
          final_response = Chat::Streaming::CompletionResponse.new
          message_id : String? = nil

          text.each_line do |line|
            next unless line.starts_with?("data:")
            data = line.lchop("data:").strip
            next if data.empty? || data == "[DONE]"

            chunk_json = JSON.parse(data)
            if id = chunk_json["id"]?.try(&.as_s?)
              unless message_id
                message_id = id
                raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).message_id(id)
              end
            end

            chunk = Chat::Streaming::CompletionChunk.from_json_value(chunk_json)
            if usage = chunk.usage
              final_response = Chat::Streaming::CompletionResponse.new(usage)
            end

            choice = chunk.choices.first?
            next unless choice
            delta = choice.delta

            if message = delta.visible_text
              raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).message(message)
            end

            if reasoning = delta.reasoning_content
              raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).reasoning_delta(nil, reasoning)
            end

            delta.tool_calls.each do |tool_call|
              index = tool_call.index
              existing = tool_calls[index]?
              if existing && tool_call.evicts?(existing[0], existing[1])
                tool_calls.delete(index)
                existing = nil
              end
              id = tool_call.id || existing.try(&.[0]) || ""
              incoming_name = tool_call.function.name
              name = incoming_name || existing.try(&.[1]) || ""
              arguments_delta = tool_call.function.arguments || ""
              existing_args = existing.try(&.[2]) || ""
              combined_arguments = existing_args + arguments_delta
              tool_calls[index] = {id, name, combined_arguments}

              if incoming_name && !incoming_name.empty?
                raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).tool_call_delta(
                  id,
                  id.empty? ? index.to_s : id,
                  Crig::ToolCallDeltaContent.name(incoming_name),
                )
              end
              unless arguments_delta.empty?
                raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).tool_call_delta(
                  id,
                  id.empty? ? index.to_s : id,
                  Crig::ToolCallDeltaContent.delta(arguments_delta),
                )
              end
            end

            if choice.finish_reason.try(&.tool_calls?)
              tool_calls.keys.sort!.each do |index|
                next unless current_tool_call = tool_calls[index]?
                id, name, arguments = current_tool_call
                tool_calls.delete(index)
                raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).tool_call(
                  Crig::RawStreamingToolCall.new(
                    id,
                    name,
                    parse_json_or_string(arguments),
                    id.empty? ? index.to_s : id,
                  )
                )
              end
            end
          end

          tool_calls.keys.sort!.each do |index|
            id, name, arguments = tool_calls[index]
            raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).tool_call(
              Crig::RawStreamingToolCall.new(
                id,
                name,
                parse_json_or_string(arguments),
                id.empty? ? index.to_s : id,
              )
            )
          end

          raw_choices << Crig::RawStreamingChoice(Crig::Client::FinalCompletionResponse).final_response(
            Crig::Client::FinalCompletionResponse.new(final_response.token_usage)
          )
          raw_choices
        end

        # ameba:enable Metrics/CyclomaticComplexity

        private def build_request_payload(request : Crig::Completion::Request::CompletionRequest) : Hash(String, JSON::Any)
          Chat::CompletionRequest.from_openai_request_params(
            Chat::OpenAIRequestParams.new(
              @model,
              request,
              @strict_tools,
              @tool_result_array_content,
              @supports_image_tool_results,
              @supports_response_format,
              @response_format_with_tools,
            )
          ).to_json_value.as_h
        end

        private def parse_json_or_string(value : String) : JSON::Any
          JSON.parse(value)
        rescue
          JSON::Any.new(value)
        end

        # OpenAI Chat Completions terminals are distributed across chunks: the
        # response ID/model/finish reason can precede the usage-only final
        # chunk. Preserve the final native frame while normalizing every field
        # once for the shared streaming boundary.
        private def parse_stream_final(text : String) : Crig::StreamFinal
          raw = JSON.parse("null")
          response_id = nil.as(String?)
          model = nil.as(String?)
          usage = Crig::Completion::Usage.new
          finish_reason = nil.as(Crig::Completion::FinishReason?)

          text.each_line do |line|
            next unless line.starts_with?("data:")
            data = line.lchop("data:").strip
            next if data.empty? || data == "[DONE]"

            chunk = JSON.parse(data)
            raw = chunk
            response_id ||= chunk["id"]?.try(&.as_s?)
            model ||= chunk["model"]?.try(&.as_s?)
            usage = parse_usage(chunk["usage"]?) if chunk["usage"]?
            finish_reason ||= chunk["choices"]?.try(&.as_a?).try(&.first?).try { |choice| choice["finish_reason"]?.try(&.as_s?) }.try { |value| Crig::Completion::FinishReason.from_wire(value) }
          end

          Crig::StreamFinal.new(
            provider: "openai",
            raw: raw,
            usage: usage,
            response_id: response_id,
            model: model,
            finish_reason: finish_reason,
          )
        end

        private def parse_usage(value : JSON::Any?) : Crig::Completion::Usage
          return Crig::Completion::Usage.new unless value
          OpenAIUsage.from_json(value.to_json).to_crig_usage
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
