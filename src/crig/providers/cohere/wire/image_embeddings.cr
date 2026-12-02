require "http/client"
require "json"
require "uri"
require "../../../embeddings/embedding"
require "../../../embeddings/image_embedding_response"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/capabilities"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../operation/image_embedding"
require "../config"
require "./embeddings"

module Crig
  module Providers
    module Cohere
      module Wire
        # The width Cohere's image embeddings come back at.
        IMAGE_EMBED_NDIMS = 1_024

        # One `/v1/embed` image reply (upstream `ImageEmbeddingResponse`):
        # `embeddings.float` holds the vectors.
        struct ImageEmbeddingReply
          include JSON::Serializable

          getter id : String?
          getter embeddings : FloatEmbeddings
          getter meta : EmbeddingMeta?

          def initialize(@embeddings : FloatEmbeddings, @id : String? = nil, @meta : EmbeddingMeta? = nil)
          end
        end

        # Cohere's float vectors, keyed by their type.
        struct FloatEmbeddings
          include JSON::Serializable

          @[JSON::Field(key: "float")]
          getter values : Array(Array(Float64))

          def initialize(@values : Array(Array(Float64)))
          end
        end

        # The image-embedding wire (upstream `providers/cohere/wire.rs::ImageEmbeddings`,
        # #2538, #2548): `POST /v1/embed` with one image as a `data:` URL.
        #
        # Cohere Embed v3 accepts a single image per call and embeds it with one
        # fixed model, so the wire's batch limit is one and it names no model of
        # its own.
        class ImageEmbeddings
          include Crig::Wire::Wire

          alias Op = Crig::Operation::ImageEmbedding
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
          getter provider : CohereConfig

          def initialize(@provider : CohereConfig)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Cohere::PROVIDER_NAME)
              .model(Cohere::EMBED_ENGLISH_V3)
              .capabilities(Crig::Wire::Capabilities.embedding(1, IMAGE_EMBED_NDIMS))
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            # The wire's batch limit is one image: a caller splits larger
            # batches into one call per image.
            image = if request.size == 1
                      request.first
                    else
                      raise Crig::EncodeError.request(
                        "Cohere embeds one image per request, not #{request.size}"
                      )
                    end

            body = JSON.build do |json|
              json.object do
                json.field "model", Cohere::EMBED_ENGLISH_V3
                json.field "images" do
                  json.array { json.string(Crig::Embeddings.image_data_url(image)) }
                end
                json.field "input_type", "image"
                json.field "embedding_types" do
                  json.array { json.string("float") }
                end
              end
            end

            target = URI.parse("#{@provider.base_url}/v1/embed").request_target
            http_request = HTTP::Request.new("POST", target)
            http_request.headers["Content-Type"] = "application/json"
            http_request.headers["Authorization"] = "Bearer #{@provider.api_key.expose}"
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              route: "/v1/embed",
              body: Crig::Wire::Body.new(body.to_slice),
            )
          end

          def decoder : ImageEmbeddingsDecoder
            ImageEmbeddingsDecoder.new
          end
        end

        # The writer an image-embedding decoder fills (upstream
        # `Out<'id, ImageEmbedding>`).
        alias ImageEmbeddingsOut = Crig::Wire::Out(
          Crig::Operation::ImageEmbedding,
          Crig::Wire::Infallible,
          Crig::Embeddings::ImageEmbeddingResponse,
          Crig::Operation::ImageEmbedding::Fold,
        )

        # Decodes one `/v1/embed` reply for a single image (upstream
        # `wire::ImageEmbeddingsDecoder`).
        class ImageEmbeddingsDecoder < Crig::Wire::Decoder(
          Crig::Operation::ImageEmbedding,
          JSON::Any,
          Crig::HttpClient::WireFrame,
          ImageEmbeddingsOut,
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(JSON::Any)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              frame.as_str,
              EMBED_REPLY_MARKERS,
            ) { |json| JSON.parse(json) }
          end

          def decode(event : JSON::Any, writer : ImageEmbeddingsOut) : Crig::Wire::Flow
            # The same 200-with-an-envelope reply the text route answers: the
            # body verbatim, with the driver stamping the status.
            unless event["embeddings"]?
              raise Crig::ProviderError.from_provider_body(event.to_json)
            end

            reply = ImageEmbeddingReply.from_json(event.to_json)
            # Each request carries one image, so any other vector count is
            # invalid.
            vectors = reply.embeddings.values
            unless vectors.size == 1
              raise Crig::ProviderError.response(
                "Expected 1 image embedding, got #{vectors.size}"
              )
            end

            usage = reply.meta.try(&.billed_units).try(&.to_usage) || Crig::Completion::Usage.new
            writer.end(
              Crig::Embeddings::ImageEmbeddingResponse.new(
                [Crig::Embeddings::Embedding.new("", vectors.first)],
                usage,
                model: Cohere::EMBED_ENGLISH_V3,
                response_id: reply.id,
              )
            )
          end
        end
      end
    end
  end
end
