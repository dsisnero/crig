require "base64"
require "digest/sha256"

module Crig
  module Providers
    module Cohere
      # Cohere Embed v3 accepts one image per request. Batch calls preserve
      # ordering by issuing the validated image requests sequentially.
      struct ImageEmbeddingModel
        include Crig::Embeddings::ImageEmbeddingModel

        MAX_DOCUMENTS   =         1
        MAX_IMAGE_BYTES = 5_000_000

        getter client : Client

        def initialize(@client : Client)
        end

        def max_documents : Int32
          MAX_DOCUMENTS
        end

        def ndims : Int32
          1024
        end

        def embed_images(images : Enumerable(Bytes)) : Array(Crig::Embeddings::Embedding)
          validated_images = images.map do |bytes|
            media_type = validate_image(bytes)
            {bytes, media_type, image_document(bytes, media_type)}
          end.to_a

          validated_images.map do |bytes, media_type, document|
            embed_image_data_url(image_data_url(bytes, media_type), document)
          end
        end

        private def validate_image(bytes : Bytes) : String
          if bytes.size > MAX_IMAGE_BYTES
            raise Crig::Embeddings::EmbeddingError.new(
              Crig::Embeddings::EmbeddingError::Kind::DocumentError,
              "Cohere image embeddings accept at most 5 MB per image; received #{bytes.size} bytes"
            )
          end

          image_media_type(bytes) || raise Crig::Embeddings::EmbeddingError.new(
            Crig::Embeddings::EmbeddingError::Kind::DocumentError,
            "Cohere image embeddings support PNG, JPEG, WebP, or GIF file bytes"
          )
        end

        private def image_media_type(bytes : Bytes) : String?
          if starts_with_bytes?(bytes, Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8])
            "image/png"
          elsif starts_with_bytes?(bytes, Bytes[0xff_u8, 0xd8_u8, 0xff_u8])
            "image/jpeg"
          elsif starts_with_bytes?(bytes, "GIF87a".to_slice) || starts_with_bytes?(bytes, "GIF89a".to_slice)
            "image/gif"
          elsif starts_with_bytes?(bytes, "RIFF".to_slice) && bytes.size >= 12 && bytes[8, 4] == "WEBP".to_slice
            "image/webp"
          end
        end

        private def starts_with_bytes?(bytes : Bytes, prefix : Bytes) : Bool
          bytes.size >= prefix.size && bytes[0, prefix.size] == prefix
        end

        private def image_data_url(bytes : Bytes, media_type : String) : String
          "data:#{media_type};base64,#{Base64.strict_encode(bytes)}"
        end

        private def image_document(bytes : Bytes, media_type : String) : String
          "#{media_type};sha256=#{Base64.urlsafe_encode(Digest::SHA256.digest(bytes), false)}"
        end

        private def embed_image_data_url(data_url : String, document : String) : Crig::Embeddings::Embedding
          body = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "model", EMBED_ENGLISH_V3
              json.field "images" do
                json.array { json.string(data_url) }
              end
              json.field "input_type", "image"
              json.field "embedding_types" do
                json.array { json.string("float") }
              end
            end
          end

          response = @client.post_json("/v1/embed", body.to_json)
          text = response.body
          unless 200 <= response.status_code < 300
            raise Crig::Embeddings::EmbeddingError.from_http_response(response.status_code, text, response.headers)
          end

          parsed = JSON.parse(text)
          if parsed["message"]?.try(&.as_s?)
            raise Crig::Embeddings::EmbeddingError.from_http_response(response.status_code, text, response.headers)
          end

          embeddings = parsed["embeddings"]["float"].as_a
          if embeddings.size != 1
            raise Crig::Embeddings::EmbeddingError.new(
              Crig::Embeddings::EmbeddingError::Kind::DocumentError,
              "Expected 1 image embedding, got #{embeddings.size}"
            )
          end

          vector = embeddings.first?.try(&.as_a?) || raise Crig::Embeddings::EmbeddingError.response_error(
            "Cohere returned an empty image embedding response"
          )
          Crig::Embeddings::Embedding.new(document, vector.map(&.as_f))
        end
      end
    end
  end
end
