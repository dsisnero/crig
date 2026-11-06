require "base64"
require "digest/sha256"
require "../encode_error"

module Crig
  module Embeddings
    # The media type of an encoded image, sniffed from its magic bytes.
    # Image-embedding wires need it twice: to reject a format the provider
    # does not accept, and to name the vector's input.
    def self.image_media_type(bytes : Bytes) : String?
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

    # Identifies image bytes by media type and a URL-safe, unpadded SHA-256
    # digest, without retaining the image or a reversible encoding. Unknown
    # formats use `application/octet-stream`; this function does not validate
    # provider support.
    def self.image_document(bytes : Bytes) : String
      media_type = image_media_type(bytes).presence || "application/octet-stream"
      digest = Digest::SHA256.digest(bytes)
      "#{media_type};sha256=#{Base64.urlsafe_encode(digest, false)}"
    end

    # The media type of an image a provider will accept, or a request failure
    # naming why not (upstream Cohere's `validate_image`): an unsupported format
    # or an image over `MAX_IMAGE_BYTES`.
    def self.validate_image(bytes : Bytes) : String
      if bytes.size > MAX_IMAGE_BYTES
        raise Crig::EncodeError.request(
          "image embeddings accept at most #{MAX_IMAGE_BYTES // 1_000_000} MB per image; " \
          "received #{bytes.size} bytes"
        )
      end

      image_media_type(bytes) || raise Crig::EncodeError.request(
        "image embeddings support PNG, JPEG, WebP, or GIF file bytes"
      )
    end

    # The image as the `data:` URL an image-embedding request carries.
    def self.image_data_url(bytes : Bytes) : String
      media_type = validate_image(bytes)
      "data:#{media_type};base64,#{Base64.strict_encode(bytes)}"
    end

    # The largest image an embedding endpoint accepts in one request.
    MAX_IMAGE_BYTES = 5_000_000

    private def self.starts_with_bytes?(bytes : Bytes, prefix : Bytes) : Bool
      bytes.size >= prefix.size && bytes[0, prefix.size] == prefix
    end
  end
end
