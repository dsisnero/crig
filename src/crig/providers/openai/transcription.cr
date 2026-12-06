require "http/formdata"

module Crig
  module Providers
    module OpenAI
      WHISPER_1 = "whisper-1"

      # How a token-billed transcription's input tokens split by modality.
      struct TranscriptionInputTokenDetails
        include JSON::Serializable

        @[JSON::Field(default: 0_i64)]
        getter audio_tokens : Int64
        @[JSON::Field(default: 0_i64)]
        getter text_tokens : Int64

        def initialize(@audio_tokens : Int64 = 0_i64, @text_tokens : Int64 = 0_i64)
        end
      end

      # Duration or token accounting selected by the wire's `type` tag.
      # Payloads that do not match a modeled shape are preserved verbatim in
      # `Other`.
      struct TranscriptionUsage
        enum Kind
          Duration
          Tokens
          Other
        end

        getter kind : Kind
        getter seconds : Float64?
        getter input_tokens : UInt64?
        getter input_token_details : TranscriptionInputTokenDetails?
        getter output_tokens : UInt64?
        getter total_tokens : UInt64?
        getter other : JSON::Any?

        def initialize(
          @kind : Kind,
          @seconds : Float64? = nil,
          @input_tokens : UInt64? = nil,
          @input_token_details : TranscriptionInputTokenDetails? = nil,
          @output_tokens : UInt64? = nil,
          @total_tokens : UInt64? = nil,
          @other : JSON::Any? = nil,
        )
        end

        def self.new(pull : JSON::PullParser) : self
          value = JSON::Any.new(pull)
          object = value.as_h?
          tag = object.try { |hash| hash["type"]? }.try(&.as_s?)
          case tag
          when "duration"
            if seconds = number_as_f64(object.try { |hash| hash["seconds"]? })
              return new(Kind::Duration, seconds: seconds)
            end
          when "tokens"
            input = object.try { |hash| hash["input_tokens"]? }.try(&.as_i64?).try { |count| count >= 0 ? count.to_u64 : nil }
            output = object.try { |hash| hash["output_tokens"]? }.try(&.as_i64?).try { |count| count >= 0 ? count.to_u64 : nil }
            total = object.try { |hash| hash["total_tokens"]? }.try(&.as_i64?).try { |count| count >= 0 ? count.to_u64 : nil }
            if input && output && total
              details = object.try { |hash| hash["input_token_details"]? }.try do |entry|
                TranscriptionInputTokenDetails.from_json(entry.to_json)
              end
              return new(Kind::Tokens, input_tokens: input, input_token_details: details, output_tokens: output, total_tokens: total)
            end
          end
          new(Kind::Other, other: value)
        end

        private def self.number_as_f64(value : JSON::Any?) : Float64?
          value.try(&.as_f?) || value.try(&.as_i64?).try(&.to_f64)
        end
      end

      struct TranscriptionResponse
        include JSON::Serializable

        getter text : String
        # Optional endpoint-reported usage; duration stays raw.
        getter usage : TranscriptionUsage?

        def initialize(@text : String, @usage : TranscriptionUsage? = nil)
        end

        def normalize : Crig::TranscriptionResponse
          usage = Crig::Completion::Usage.new
          if (reported = @usage) && reported.kind.tokens?
            usage = Crig::Completion::Usage.new(
              input_tokens: reported.input_tokens,
              output_tokens: reported.output_tokens,
              total_tokens: reported.total_tokens,
            )
          end
          # The driver stamps the reply document after the wire decodes it.
          Crig::TranscriptionResponse.new(@text, usage: usage)
        end

        def to_crig_response : Crig::TranscriptionResponse
          normalize
        end
      end
    end
  end
end
