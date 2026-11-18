require "../../spec_helper"

# Ports upstream `embeddings/embedding.rs` public image helpers that the image
# embedding wires share: magic-byte media-type sniffing and a URL-safe,
# unpadded SHA-256 document identifier.

PNG_BYTES     = Bytes[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
JPEG_BYTES    = Bytes[0xff, 0xd8, 0xff, 0xe0]
GIF87_BYTES   = "GIF87a".to_slice
GIF89_BYTES   = "GIF89a".to_slice
WEBP_BYTES    = "RIFF".to_slice + Bytes[0x00, 0x00, 0x00, 0x00] + "WEBP".to_slice
UNKNOWN_BYTES = "not an image".to_slice

describe Crig::Embeddings do
  describe ".image_media_type" do
    it "sniffs PNG, JPEG, GIF, and WebP magic bytes" do
      Crig::Embeddings.image_media_type(PNG_BYTES).should eq("image/png")
      Crig::Embeddings.image_media_type(JPEG_BYTES).should eq("image/jpeg")
      Crig::Embeddings.image_media_type(GIF87_BYTES).should eq("image/gif")
      Crig::Embeddings.image_media_type(GIF89_BYTES).should eq("image/gif")
      Crig::Embeddings.image_media_type(WEBP_BYTES).should eq("image/webp")
    end

    it "returns nil for unknown formats" do
      Crig::Embeddings.image_media_type(UNKNOWN_BYTES).should be_nil
    end
  end

  describe ".image_document" do
    it "names the media type and a URL-safe unpadded SHA-256 digest" do
      document = Crig::Embeddings.image_document(PNG_BYTES)

      # The whole identifier, not just its shape: a document names the vector's
      # input, so two implementations must agree on it byte for byte or the same
      # image is two documents to a store. (The digest below is
      # `Base64.urlsafe_encode64(Digest::SHA256.digest(bytes), padding: false)`
      # computed independently of this port.)
      document.should eq("image/png;sha256=TEtqO-ExSrhhOL70MU3eAi5gCWDYaJosj4YxgC0g2rY")
    end

    it "defaults unknown formats to application/octet-stream" do
      Crig::Embeddings.image_document(UNKNOWN_BYTES).should eq(
        "application/octet-stream;sha256=VGRTPJZHtn6zIMQMzFlZU3wJECrnU4j2p2dbQz50XJ0"
      )
    end
  end
end
