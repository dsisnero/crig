require "json"
require "http/client"
require "uri"
require "base64"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../encode_error"
require "../../../operation/transcription"
require "../../../operation/stamped"
require "../../../transcription"
require "../../internal/wire"
require "./transcription_body"
require "../config"
require "../transcription"

module Crig
  module Providers
    module OpenAI
      module Wire
        # Decodes a whole transcription reply (upstream `TranscriptionsDecoder`):
        # the endpoint reports the transcript and, on token-billed models, the
        # usage it cost, which normalizes into the response's usage.
        class TranscriptionsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Transcription,
          TranscriptionResponse,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::Transcription,
            Crig::Wire::Infallible,
            Crig::TranscriptionResponse,
            Crig::Operation::Transcription::Fold,
          ),
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(TranscriptionResponse)
            Crig::Providers::Internal::Wire.classify_untyped_line(frame.as_str.to_slice) do |json|
              TranscriptionResponse.from_json(json)
            end
          end

          def decode(
            event : TranscriptionResponse,
            writer : Crig::Wire::Out(
              Crig::Operation::Transcription,
              Crig::Wire::Infallible,
              Crig::TranscriptionResponse,
              Crig::Operation::Transcription::Fold,
            ),
          ) : Crig::Wire::Flow
            writer.end(event.normalize)
          end
        end

        # The transcription wire (upstream `providers::openai::wire::Transcriptions`,
        # #2538): a `POST` of the audio to the dialect's transcription path; an
        # OpenAI-family upload is multipart with the model in the form, an
        # Azure deployment is in the URL, and OpenRouter's route takes a JSON
        # body carrying the audio as base64 `input_audio`.
        class Transcriptions
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Transcription
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): none, unless the wire's operation has one to
          # rebuild (every completion wire names its own).
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            Crig::Wire::Document::Unreassembled(Frame).new
          end

          alias Payload = Crig::Wire::Encoded

          # Which provider, and how to reach it.
          getter provider : OpenAIConfig
          # Transcription model or Azure deployment identifier.
          getter model : String
          # Headers the calling client stamps onto the request, after the
          # dialect's own (a gateway's identity envelope).
          getter headers : Hash(String, String)

          def initialize(
            @provider : OpenAIConfig,
            @model : String,
            @headers : Hash(String, String) = {} of String => String,
          )
          end

          # Stamp the calling client's headers onto every request this wire
          # builds (upstream's per-client default headers).
          def with_headers(headers : Hash(String, String)) : self
            Transcriptions.new(@provider, @model, headers)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name).model(@model)
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            quirks = @provider.dialect.quirks
            path = quirks.transcription_path
            uri = @provider.modality_uri("transcription", path, @model)
            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)
            @headers.each { |name, value| http_request.headers[name] = value }

            body = case quirks.transcription_body
                   in .multipart?
                     Crig::Wire::Body.multipart(multipart_body(request))
                   in .input_audio_json?
                     http_request.headers["Content-Type"] = "application/json"
                     Crig::Wire::Body.new(input_audio_body(request).to_slice)
                   end

            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: path,
              body: body,
            )
          end

          def decoder : TranscriptionsDecoder
            TranscriptionsDecoder.new
          end

          # The stored form (upstream's derive): the configuration and the
          # model. A calling client's identity headers are not part of it — a
          # session token is a credential.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
              json.field("model", @model)
            end
          end

          # The wire a stored document describes.
          def self.from_json(string : String) : self
            value = JSON.parse(string)
            new(OpenAIConfig.from_json_value(value["provider"]), value["model"].as_s)
          end

          # OpenAI's multipart upload: the audio as a file part beside the
          # per-request options.
          private def multipart_body(request : Op::Request) : Crig::HttpClient::MultipartForm
            form = Crig::HttpClient::MultipartForm.new
            # Azure addresses its deployment through the URL rather than the form.
            form = form.text("model", @model) unless @provider.dialect.quirks.routing.azure_deployment?
            form = form.part(
              Crig::HttpClient::Part.bytes("file", request.data).filename(request.filename)
            )
            if language = request.language
              form = form.text("language", language)
            end
            if prompt = request.prompt
              form = form.text("prompt", prompt)
            end
            if temperature = request.temperature
              form = form.text("temperature", temperature.to_s)
            end
            if additional_params = request.additional_params
              additional_params_object(additional_params).each do |name, value|
                # Form strings must not acquire JSON quotation marks.
                form = form.text(name, value.as_s? || value.to_json)
              end
            end
            form
          end

          # Encode base64 audio under `input_audio`, inferring the format from
          # the filename. Reject top-level prompts and non-object additional
          # parameters.
          private def input_audio_body(request : Op::Request) : String
            if request.prompt
              raise Crig::EncodeError.request(
                %(OpenRouter STT does not support a top-level prompt field. ) +
                %(Provider-specific prompt options can be passed via `additional_params`. ) +
                %(Example: {"provider": {"options": {"<provider>": {"prompt": "<text>"}}}})
              )
            end

            JSON.build do |json|
              json.object do
                json.field "model", @model
                json.field "input_audio" do
                  json.object do
                    json.field "data", Base64.strict_encode(request.data)
                    json.field "format", audio_format_of(request.filename)
                  end
                end
                json.field "language", request.language if request.language
                json.field "temperature", request.temperature if request.temperature
                if additional_params = request.additional_params
                  additional_params_object(additional_params).each do |name, value|
                    json.field(name) { json.raw(value.to_json) }
                  end
                end
              end
            end
          end

          # A transcription request's `additional_params`, as an object.
          private def additional_params_object(params : JSON::Any) : Hash(String, JSON::Any)
            params.as_h? || raise Crig::EncodeError.request(
              "additional transcription parameters must be a JSON object"
            )
          end

          # Infer the audio container from a case-insensitive filename
          # extension. Unknown or absent extensions default to `wav`.
          private def audio_format_of(filename : String) : String
            case File.extname(filename).downcase.lchop('.')
            when "mp3"  then "mp3"
            when "flac" then "flac"
            when "m4a"  then "m4a"
            when "ogg"  then "ogg"
            when "webm" then "webm"
            when "aac"  then "aac"
            else             "wav"
            end
          end
        end
      end
    end
  end
end
