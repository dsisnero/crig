require "json"
require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../encode_error"
require "../../../json_utils"
require "../../../operation/audio_generation"
require "../../../audio_generation"
require "../../internal/wire"
require "./speech_body"
require "./speech_decoder"
require "../config"

module Crig
  module Providers
    module OpenAI
      module Wire
        # The speech wire (upstream `providers::openai::wire::Speech`, #2538):
        # a JSON `POST` of the text and its voice to the dialect's speech
        # path, in the dialect's body and reply shape.
        class Speech
          include Crig::Wire::Wire

          alias Op = Crig::Operation::AudioGeneration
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
          # The speech model (Hyperbolic's language tag).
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
            Speech.new(@provider, @model, headers)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name).model(@model)
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            quirks = @provider.dialect.quirks
            path = quirks.audio_generation_path
            body = body_for(quirks.speech_body, request)
            # Caller parameters take precedence, including response format and
            # instructions.
            if additional_params = request.additional_params
              Crig::JSONUtils.merge_inplace(body, additional_params)
            end

            # Azure versions its speech endpoint separately from every other
            # route, so this one request carries its own `api-version`.
            uri = @provider.speech_uri(path, @model)
            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
            http_request.headers["Content-Type"] = "application/json"
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)
            @headers.each { |name, value| http_request.headers[name] = value }

            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: path,
              body: Crig::Wire::Body.new(body.to_json.to_slice),
            )
          end

          # The stored form (upstream's derive): the configuration and the
          # model. A calling client's identity headers are not part of it.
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

          def decoder : SpeechDecoder
            SpeechDecoder.new(@provider.dialect.quirks.speech_body)
          end

          private def body_for(body : SpeechBody, request : Op::Request) : JSON::Any
            JSON.parse(JSON.build do |json|
              json.object do
                case body
                in .open_ai?
                  json.field "model", @model
                  json.field "input", request.text
                  json.field "voice", request.voice
                  json.field "speed", request.speed
                in .xai?
                  # xAI requires a default voice when the caller leaves it
                  # empty, and takes no model at all.
                  json.field "text", request.text
                  json.field "voice_id", request.voice.empty? ? "eve" : request.voice
                  json.field "language", "en"
                in .hyperbolic?
                  # This endpoint is addressed by language, so the identifier
                  # the caller passes as the model IS the language tag.
                  json.field "language", @model
                  json.field "speaker", request.voice
                  json.field "text", request.text
                  json.field "speed", request.speed
                end
              end
            end)
          end
        end
      end
    end
  end
end
