require "base64"
require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../json_utils"
require "../../../operation/image_generation"
require "../client"
require "../types"
require "./images_decoder"

module Crig
  module Providers
    module Gemini
      module Wire
        # Gemini's image-generation wire (upstream
        # `providers::gemini::image_generation`, #2538): `generateContent`
        # asked for image output, whose reply carries the image base64-encoded
        # in an `inlineData` part. Both modes read a whole response document.
        class Images
          include Crig::Wire::Wire

          alias Op = Crig::Operation::ImageGeneration
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): none, unless the wire's operation has one to
          # rebuild (every completion wire names its own).
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            Crig::Wire::Document::Unreassembled(Frame).new
          end

          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter provider : GeminiConfig
          # Name of the image model.
          getter model : String

          def initialize(@provider : GeminiConfig, @model : String)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Crig::Providers::Gemini::PROVIDER_NAME).model(@model)
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            body = create_request_body(request)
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

          def decoder : ImagesDecoder
            ImagesDecoder.new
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

          # The prompt as a text part, with `responseModalities: ["IMAGE"]` and
          # the aspect ratio the requested dimensions imply. Caller parameters
          # merge last, so they can reach the endpoint's other fields and
          # override what is derived above (upstream `create_request_body` and
          # its `merge_json_deep`).
          private def create_request_body(request : Op::Request) : String
            image_config = {} of String => JSON::Any
            if ratio = aspect_ratio(request.width, request.height)
              image_config["aspectRatio"] = JSON::Any.new(ratio)
            end
            payload = JSON.parse({
              "contents" => [{"role" => "user", "parts" => [{"text" => request.prompt}]}],
              "generationConfig" => {"responseModalities" => ["IMAGE"], "imageConfig" => image_config},
              "toolConfig" => nil, "safetySettings" => nil, "systemInstruction" => nil,
            }.to_json)
            if additional_params = request.additional_params
              payload = merge_json_deep(payload, additional_params)
            end
            payload.to_json
          end

          # Merge `source` into `target` key by key rather than replacing the
          # objects the request derived (upstream `merge_json_deep`): a caller
          # naming one image-config field keeps the ratio this wire computed.
          private def merge_json_deep(target : JSON::Any, source : JSON::Any) : JSON::Any
            target_hash = target.as_h?
            source_hash = source.as_h?
            return source unless target_hash && source_hash

            merged = target_hash.dup
            source_hash.each do |key, value|
              merged[key] = merged[key]?.try { |existing| merge_json_deep(existing, value) } || value
            end
            JSON.parse(merged.to_json)
          end

          # The image shape Gemini accepts, keyed off the requested dimensions.
          # Zero on either side states no ratio at all.
          private def aspect_ratio(width : Int32, height : Int32) : String?
            return if width == 0 || height == 0
            return "1:1" if width == height
            return "3:4" if width &* 3 == height &* 4
            return "4:3" if width &* 4 == height &* 3
            return "9:16" if width &* 9 == height &* 16
            "16:9" if width &* 16 == height &* 9
          end
        end
      end
    end
  end
end
