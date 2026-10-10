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

      document.should start_with("image/png;sha256=")
      suffix = document.split("sha256=", limit: 2)[1]
      suffix.should_not contain("+")
      suffix.should_not contain("/")
      suffix.should_not contain("=")
      suffix.size.should eq(43)
    end

    it "defaults unknown formats to application/octet-stream" do
      Crig::Embeddings.image_document(UNKNOWN_BYTES).should start_with("application/octet-stream;sha256=")
    end
  end
end
