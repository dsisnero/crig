require "base64"
require "digest/sha256"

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

    private def self.starts_with_bytes?(bytes : Bytes, prefix : Bytes) : Bool
      bytes.size >= prefix.size && bytes[0, prefix.size] == prefix
    end
  end
end
