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
        getter input_tokens : Int64?
        getter input_token_details : TranscriptionInputTokenDetails?
        getter output_tokens : Int64?
        getter total_tokens : Int64?
        getter other : JSON::Any?

        def initialize(
          @kind : Kind,
          @seconds : Float64? = nil,
          @input_tokens : Int64? = nil,
          @input_token_details : TranscriptionInputTokenDetails? = nil,
          @output_tokens : Int64? = nil,
          @total_tokens : Int64? = nil,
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
            input = object.try { |hash| hash["input_tokens"]? }.try(&.as_i64?)
            output = object.try { |hash| hash["output_tokens"]? }.try(&.as_i64?)
            total = object.try { |hash| hash["total_tokens"]? }.try(&.as_i64?)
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
          # The reply document is written where the body is still in hand
          # (`TranscriptionModel#transcription`).
          Crig::TranscriptionResponse.new(@text, usage: usage)
        end

        def to_crig_response : Crig::TranscriptionResponse
          normalize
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
          if language = request.language
            form.field("language", language)
          end
          if prompt = request.prompt
            form.field("prompt", prompt)
          end
          if temperature = request.temperature
            form.field("temperature", temperature.to_s)
          end
          if additional_params = request.additional_params
            additional_params.as_h.each do |key, value|
              form.field(key, value.to_s)
            end
          end
          form.finish

          response = HTTP::Client.exec(
            "POST",
            "#{@client.base_url.rstrip('/')}/audio/transcriptions",
            headers: HTTP::Headers{
              "Authorization" => "Bearer #{@client.api_key.token}",
              "Content-Type"  => form.content_type,
              "Accept"        => "application/json",
            },
            body: io.to_s,
          )
          text = response.body

          if response.status_code >= 400
            raise Crig::TranscriptionError.from_http_response(response.status_code, text, response.headers)
          end

          parsed = JSON.parse(text)
          if parsed["error"]?
            raise Crig::TranscriptionError.from_http_response(response.status_code, text, response.headers)
          end

          crig_response = TranscriptionResponse.from_json(text).to_crig_response
          crig_response.raw = parsed
          crig_response
        end
      end

      struct Client
        include Crig::TranscriptionClient(Crig::Providers::OpenAI::TranscriptionModel)

        def transcription_model(model : String) : Crig::Providers::OpenAI::TranscriptionModel
          Crig::Providers::OpenAI::TranscriptionModel.make(self, model)
        end
      end
    end
  end
end
