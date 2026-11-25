require "json"
require "http/client"
require "uri"
require "base64"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../encode_error"
require "../../../json_utils"
require "../../../operation/image_generation"
require "../../../image_generation"
require "../../internal/wire"
require "./image_body"
require "../config"

module Crig
  module Providers
    module OpenAI
      module Wire
        # One generated image, as every JSON dialect on this wire returns it
        # (upstream `ImageDatum`).
        struct ImageDatum
          getter b64_json : String

          def initialize(@b64_json : String)
          end

          def self.from_json_value(value : JSON::Any) : self
            encoded = value["b64_json"]?.try(&.as_s?) || raise JSON::ParseException.new(
              "an image entry carries no b64_json", 0, 0
            )
            new(encoded)
          end
        end

        # A base64 image sent as a bare string or as an object with an
        # `image` field (upstream `ImagesReplyImage`: Hyperbolic keys it,
        # Venice sends it bare).
        struct ImagesReplyImage
          getter image : String

          def initialize(@image : String)
          end

          def self.from_json_value(value : JSON::Any) : self
            case raw = value.raw
            when String
              new(raw)
            when Hash
              encoded = value["image"]?.try(&.as_s?) || raise JSON::ParseException.new(
                "an image object carries no image", 0, 0
              )
              new(encoded)
            else
              raise JSON::ParseException.new("an image reply is a string or an image object", 0, 0)
            end
          end
        end

        # A JSON image reply accepting `data` and `images` arrays, keeping
        # whatever else the dialect sent (upstream `ImagesReply`): `created`,
        # Venice's `id`/`timing`, and any field this build does not model.
        struct ImagesReply
          getter data : Array(ImageDatum)
          getter images : Array(ImagesReplyImage)
          getter extra : JSON::Any

          def initialize(
            @data : Array(ImageDatum) = [] of ImageDatum,
            @images : Array(ImagesReplyImage) = [] of ImagesReplyImage,
            @extra : JSON::Any = JSON::Any.new({} of String => JSON::Any),
          )
          end

          def self.from_json_value(value : JSON::Any) : self
            object = value.as_h? || raise JSON::ParseException.new("an image reply is an object", 0, 0)
            data = (object["data"]?.try(&.as_a?) || [] of JSON::Any).map do |entry|
              ImageDatum.from_json_value(entry)
            end
            images = (object["images"]?.try(&.as_a?) || [] of JSON::Any).map do |entry|
              ImagesReplyImage.from_json_value(entry)
            end
            extra = JSON.parse(
              object.reject { |key, _| key == "data" || key == "images" }.to_json
            )
            new(data, images, extra)
          end

          # The first image's base64 payload, whichever key the dialect used,
          # or nil when the reply names none.
          def first_base64 : String?
            encoded = data.first?.try(&.b64_json) || images.first?.try(&.image)
            encoded unless encoded.nil? || encoded.empty?
          end
        end

        # What a reply is: a JSON envelope, as OpenAI, xAI and Hyperbolic
        # answer, or the image bytes themselves, as the Hugging Face router
        # does (upstream `ImagesEvent`).
        alias ImagesEvent = ImagesReply | Bytes

        # Decodes a whole image reply (upstream `ImagesDecoder`). Carries the
        # dialect's [`ImageBody`] because the request shape names the reply
        # shape.
        class ImagesDecoder < Crig::Wire::Decoder(
          Crig::Operation::ImageGeneration,
          ImagesEvent,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::ImageGeneration,
            Crig::Wire::Infallible,
            Crig::ImageGenerationResponse,
            Crig::Operation::ImageGeneration::Fold,
          ),
        )
          getter body : ImageBody

          def initialize(@body : ImageBody = ImageBody::OpenAi)
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ImagesEvent)
            if @body.hugging_face?
              # Preserve the raw image bytes even when framing recognized
              # valid UTF-8.
              frame_bytes = frame.bytes || frame.as_str.to_slice
              Crig::Wire::WireEvent(ImagesEvent).known(frame_bytes)
            else
              Crig::Providers::Internal::Wire.classify_untyped_line(frame.as_str.to_slice) do |json|
                ImagesReply.from_json_value(JSON.parse(json))
              end.map { |reply| reply.as(ImagesEvent) }
            end
          end

          def decode(
            event : ImagesEvent,
            writer : Crig::Wire::Out(
              Crig::Operation::ImageGeneration,
              Crig::Wire::Infallible,
              Crig::ImageGenerationResponse,
              Crig::Operation::ImageGeneration::Fold,
            ),
          ) : Crig::Wire::Flow
            if event.is_a?(Bytes)
              # The image is already the payload, and the reply is not a
              # document, so `raw` stays null rather than restating the bytes.
              writer.end(Crig::ImageGenerationResponse.new(event))
            else
              encoded = event.first_base64 || raise Crig::ProviderError.response("missing image data")
              image = begin
                Base64.decode(encoded)
              rescue error : Base64::Error
                raise Crig::ProviderError.response(error.message || "invalid image data")
              end
              writer.end(Crig::ImageGenerationResponse.new(image))
            end
          end
        end

        # The image-generation wire (upstream `providers::openai::wire::Images`,
        # #2538): a JSON `POST` of the prompt and its dimensions to the
        # dialect's image path, in the dialect's body and reply shape.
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

          # Which provider, and how to reach it.
          getter provider : OpenAIConfig
          # The image model.
          getter model : String

          def initialize(@provider : OpenAIConfig, @model : String)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name).model(@model)
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            quirks = @provider.dialect.quirks
            path = quirks.image_generation_path
            body = body_for(quirks.image_body, request)
            # Merged last, so a caller can reach the endpoint's other
            # parameters and override what is derived above.
            if additional_params = request.additional_params
              Crig::JSONUtils.merge_inplace(body, additional_params)
            end

            uri = @provider.modality_uri("image generation", path, @model)
            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            http_request = HTTP::Request.new("POST", URI.parse(uri).request_target)
            http_request.headers["Content-Type"] = "application/json"
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)

            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: path,
              body: Crig::Wire::Body.new(body.to_json.to_slice),
            )
          end

          def decoder : ImagesDecoder
            ImagesDecoder.new(@provider.dialect.quirks.image_body)
          end

          private def body_for(body : ImageBody, request : Op::Request) : JSON::Any
            JSON.parse(JSON.build do |json|
              json.object do
                case body
                in .open_ai?
                  json.field "model", @model
                  json.field "prompt", request.prompt
                  json.field "size", "#{request.width}x#{request.height}"
                in .xai?
                  # xAI takes no `size` and answers with a URL unless asked
                  # for base64, which is the only form this wire decodes.
                  json.field "model", @model
                  json.field "prompt", request.prompt
                  json.field "response_format", "b64_json"
                  json.field "aspect_ratio", "1:1"
                in .hyperbolic?
                  json.field "model_name", @model
                  json.field "prompt", request.prompt
                  json.field "height", request.height
                  json.field "width", request.width
                in .venice?
                  json.field "model", @model
                  json.field "prompt", request.prompt
                  json.field "width", request.width
                  json.field "height", request.height
                in .hugging_face?
                  # The model is addressed through the URL, not the body.
                  json.field "inputs", request.prompt
                  json.field "parameters" do
                    json.object do
                      json.field "width", request.width
                      json.field "height", request.height
                    end
                  end
                end
              end
            end)
          end
        end
      end
    end
  end
end
