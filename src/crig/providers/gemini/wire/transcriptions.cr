require "base64"
require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../operation/transcription"
require "../client"
require "../completion"
require "./transcriptions_decoder"

module Crig
  module Providers
    module Gemini
      module Wire
        # Gemini's transcription wire (upstream `providers::gemini::transcription`,
        # #2538): a `POST` of `generateContent` whose audio rides inline,
        # base64-encoded, under a transcription system instruction. Both modes
        # send JSON and read a whole reply.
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

          # The instruction every transcription request carries (upstream
          # `transcription.rs`'s `TRANSCRIPTION_PREAMBLE`).
          TRANSCRIPTION_PREAMBLE = "Translate the provided audio exactly. Do not add additional information."

          # Default container for a filename this build cannot name, which is
          # upstream's `mime_guess` fallback.
          DEFAULT_AUDIO_MIME = "audio/mpeg"

          # The containers this build names. Upstream asks the `mime_guess`
          # crate, whose table is far larger; the fallback above is the same, so
          # only an exotic extension with a table entry there differs. Crystal's
          # stdlib ships no MIME table and a shard for one is not worth it — a
          # documented, narrow divergence (see `plans/v43.md` Phase 11).
          AUDIO_MIME_TYPES = {
            ".wav"  => "audio/wav",
            ".mp3"  => "audio/mpeg",
            ".m4a"  => "audio/mp4",
            ".mp4"  => "audio/mp4",
            ".flac" => "audio/flac",
            ".aac"  => "audio/aac",
            ".ogg"  => "audio/ogg",
          }

          # The provider this wire speaks to.
          getter provider : GeminiConfig
          # The model transcribing.
          getter model : String

          def initialize(@provider : GeminiConfig, @model : String)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Crig::Providers::Gemini::PROVIDER_NAME).model(@model)
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = transcription_body(request)
            path = "/v1beta/models/#{@model}:generateContent"
            http_request = HTTP::Request.new("POST", URI.parse(@provider.uri(path)).request_target)
            http_request.headers["Content-Type"] = "application/json"

            # Gemini reports no transport request-id header.
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              route: path,
              body: Crig::Wire::Body.new(body.to_slice),
            )
          end

          def decoder : TranscriptionsDecoder
            TranscriptionsDecoder.new
          end

          # The stored form (upstream's derive): the configuration and the
          # model.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
              json.field("model", @model)
            end
          end

          # The wire a stored document describes.
          def self.from_json(string : String) : self
            value = JSON.parse(string)
            new(GeminiConfig.from_json(value["provider"].to_json), value["model"].as_s)
          end

          # Audio as inline base64 with a transcription system instruction
          # (upstream `transcription_body`): `additional_params` becomes the
          # generation config, and a temperature named on the request outranks
          # one carried inside it.
          private def transcription_body(request : Op::Request) : String
            config = request.additional_params
              .try { |params| GenerationConfig.from_json(params.to_json) } || GenerationConfig.new
            if temperature = request.temperature
              config = GenerationConfig.new(
                temperature: temperature,
                max_output_tokens: config.max_output_tokens,
                response_mime_type: config.response_mime_type,
                response_schema: config.response_schema,
                thinking_config: config.thinking_config,
                image_config: config.image_config,
              )
            end

            body = GenerateContentRequest.new(
              contents: [
                Content.new(
                  [
                    Part.new(
                      PartKind.inline_data(Blob.new(audio_mime_type(request.filename), Base64.strict_encode(request.data))),
                      thought: false,
                    ),
                  ],
                  role: Role::User,
                ),
              ],
              generation_config: config.empty? ? nil : config,
              system_instruction: Content.new(
                [Part.text(TRANSCRIPTION_PREAMBLE)],
                role: Role::Model,
              ),
            )
            body.to_json
          end

          # The request supplies no explicit MIME type, so infer it from the
          # filename (upstream `mime_guess`, defaulting to `audio/mpeg`).
          private def audio_mime_type(filename : String) : String
            AUDIO_MIME_TYPES[File.extname(filename).downcase]? || DEFAULT_AUDIO_MIME
          end
        end
      end
    end
  end
end
