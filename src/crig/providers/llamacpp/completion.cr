module Crig
  module Providers
    module Llamacpp
      # Server-reported timing and throughput fields. Missing fields are nil;
      # these measurements are separate from normalized token usage.
      struct Timings
        include JSON::Serializable

        @[JSON::Field(key: "cache_n", emit_null: false)]
        getter cache_n : Int32?
        @[JSON::Field(key: "prompt_n", emit_null: false)]
        getter prompt_n : Int32?
        @[JSON::Field(key: "prompt_ms", emit_null: false)]
        getter prompt_ms : Float64?
        @[JSON::Field(key: "prompt_per_token_ms", emit_null: false)]
        getter prompt_per_token_ms : Float64?
        @[JSON::Field(key: "prompt_per_second", emit_null: false)]
        getter prompt_per_second : Float64?
        @[JSON::Field(key: "predicted_n", emit_null: false)]
        getter predicted_n : Int32?
        @[JSON::Field(key: "predicted_ms", emit_null: false)]
        getter predicted_ms : Float64?
        @[JSON::Field(key: "predicted_per_token_ms", emit_null: false)]
        getter predicted_per_token_ms : Float64?
        @[JSON::Field(key: "predicted_per_second", emit_null: false)]
        getter predicted_per_second : Float64?

        def initialize(
          @cache_n : Int32? = nil,
          @prompt_n : Int32? = nil,
          @prompt_ms : Float64? = nil,
          @prompt_per_token_ms : Float64? = nil,
          @prompt_per_second : Float64? = nil,
          @predicted_n : Int32? = nil,
          @predicted_ms : Float64? = nil,
          @predicted_per_token_ms : Float64? = nil,
          @predicted_per_second : Float64? = nil,
        )
        end
      end

      # Typed chat-completions payload with optional llama.cpp timings, shaped
      # like the flattened upstream wire: the OpenAI-compatible fields live at
      # the top level and `timings` is an addition to them, not a replacement.
      struct CompletionResponse
        getter id : String
        getter object : String
        getter created : Int64
        getter model : String
        getter system_fingerprint : String?
        getter choices : Array(Crig::Providers::OpenAI::Chat::Choice)
        getter usage : Crig::Providers::OpenAI::OpenAIUsage?
        getter timings : Timings?

        def initialize(
          @id : String,
          @object : String,
          @created : Int64,
          @model : String,
          @choices : Array(Crig::Providers::OpenAI::Chat::Choice),
          @system_fingerprint : String? = nil,
          @usage : Crig::Providers::OpenAI::OpenAIUsage? = nil,
          @timings : Timings? = nil,
        )
        end

        def self.from_json(string_or_io : String | IO) : self
          value = JSON.parse(string_or_io)
          openai = Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(value)
          new(
            openai.id,
            openai.object,
            openai.created,
            openai.model,
            openai.choices,
            openai.system_fingerprint,
            openai.usage,
            value["timings"]?.try { |timings| Timings.from_json(timings.to_json) },
          )
        end

        def text_response : String?
          choice = @choices.first?
          return unless choice

          message = choice.message
          content = message.assistant_content.map(&.text).reject(&.empty?)
          if refusal = Crig::Providers::OpenAI::Chat::Message.assistant_refusal_fallback(message.assistant_content, message.refusal)
            content << refusal
          end

          joined = content.join('\n')
          joined.empty? ? nil : joined
        end

        def to_json : String
          JSON.build do |json|
            to_json(json)
          end
        end

        def to_json(json : JSON::Builder)
          json.object do
            json.field "id", @id
            json.field "object", @object
            json.field "created", @created
            json.field "model", @model
            if system_fingerprint = @system_fingerprint
              json.field "system_fingerprint", system_fingerprint
            end
            json.field "choices" do
              json.array do
                @choices.each do |choice|
                  json.object do
                    json.field "index", choice.index
                    json.field "message" do
                      choice.message.to_json_value.to_json(json)
                    end
                    if logprobs = choice.logprobs
                      json.field "logprobs" do
                        logprobs.to_json(json)
                      end
                    end
                    json.field "finish_reason", choice.finish_reason
                  end
                end
              end
            end
            if usage = @usage
              json.field "usage" do
                usage.to_json(json)
              end
            end
            if timings = @timings
              json.field "timings" do
                timings.to_json(json)
              end
            end
          end
        end
      end
    end
  end
end
