require "../../../../spec_helper"

# Cohere's image-embedding wire (upstream `providers/cohere/wire.rs`'s
# `ImageEmbeddings`, #2538, #2548): `POST /v1/embed` with exactly one image, sent
# as a `data:` URL, and one vector back. Cohere Embed v3 accepts a single image
# per call, so a larger batch is the caller's to split.
private alias ImageWire = Crig::Providers::Cohere::Wire::ImageEmbeddings
private alias ImageConfig = Crig::Providers::Cohere::CohereConfig

# The image-embedding operation, for the driver call below.
private alias ImageOp = Crig::Operation::ImageEmbedding

# A one-pixel PNG-headed byte string: enough for the wire's media-type sniff.
private def png_image(tail : String = "only") : Bytes
  Bytes.new(8) { |index| [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a][index].to_u8 } + tail.to_slice
end

# A transport that answers with one whole body and remembers what it was sent.
private class CohereImageTransport
  include Crig::Wire::Transport

  getter requests = [] of HTTP::Request
  getter bodies = [] of Bytes

  def initialize(@reply : String)
  end

  def send(payload : Crig::Wire::Encoded, _exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @requests << payload.request
    @bodies << (payload.body.bytes || Bytes.empty)
    Crig::Wire::Opening(Crig::HttpClient::WireFrame).ready(
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
        [Crig::HttpClient::WireFrame.text(@reply)]
      ).with_document(JSON.parse(@reply))
    )
  end
end

private def cohere_image_wire : ImageWire
  ImageConfig.new("cohere-test-key").image_embedding
end

# One `/v1/embed` image reply: `embeddings.float` holds exactly one vector.
private def cohere_image_reply(first : Float64 = 0.5) : String
  %({"id":"img-#{first}","embeddings":{"float":[[#{first},1.0]]},"meta":{"api_version":{"version":"1"},"billed_units":{"search_units":0,"classifications":0,"images":1}}})
end

describe Crig::Providers::Cohere::Wire::ImageEmbeddings do
  # upstream `an_image_request_carries_exactly_one_image`
  it "carries exactly one image, as a data URL" do
    wire = cohere_image_wire
    expect_raises(Crig::EncodeError) do
      wire.encode([png_image("first"), png_image("second")], Crig::Wire::Mode::Unary)
    end

    transport = CohereImageTransport.new(cohere_image_reply)
    Crig::Driver::Model.new(wire, transport).call([png_image])

    request = transport.requests.first
    request.method.should eq("POST")
    request.resource.should eq("/v1/embed")
    request.headers["Authorization"].should eq("Bearer cohere-test-key")

    body = JSON.parse(String.new(transport.bodies.first))
    # Cohere Embed v3 embeds images with one fixed model.
    body["model"].as_s.should eq(Crig::Providers::Cohere::EMBED_ENGLISH_V3)
    body["input_type"].as_s.should eq("image")
    body["embedding_types"].as_a.map(&.as_s).should eq(["float"])
    body["images"].as_a.size.should eq(1)
    body["images"][0].as_s.should start_with("data:image/png;base64,")
  end

  # upstream `an_image_the_provider_will_not_accept_never_reaches_the_wire`
  it "refuses an image it cannot send, before building a request" do
    wire = cohere_image_wire

    error = expect_raises(Crig::EncodeError) do
      wire.encode(["not an image".to_slice], Crig::Wire::Mode::Unary)
    end
    # An encode failure is a request failure, never a provider one.
    error.provider_error.kind.request?.should be_true
    error.message.to_s.should contain("PNG, JPEG, WebP, or GIF")

    transport = CohereImageTransport.new(cohere_image_reply)
    expect_raises(Crig::ProviderError) do
      Crig::Driver::Model.new(wire, transport).call(["not an image".to_slice])
    end
    # Nothing was sent.
    transport.requests.should be_empty
  end

  it "refuses an image over the size limit" do
    oversized = Bytes.new(5_000_001) { 0_u8 }
    expect_raises(Crig::EncodeError) do
      cohere_image_wire.encode([oversized], Crig::Wire::Mode::Unary)
    end
  end

  it "reports one document and the image width, and names its dialect" do
    wire = cohere_image_wire
    wire.describe.name.should eq("cohere")
    wire.describe.model.should eq(Crig::Providers::Cohere::EMBED_ENGLISH_V3)
    wire.describe.capabilities.max_documents.should eq(1)
    wire.describe.capabilities.ndims.should eq(1_024)
  end

  # upstream `a_single_image_embed_captures_the_bare_document`
  it "folds one image's vector, naming the input by digest" do
    image = png_image
    transport = CohereImageTransport.new(cohere_image_reply)

    response = Crig::Driver::Model.new(cohere_image_wire, transport).call([image])

    # One request, one page: `raw` is that document itself.
    response.raw.should be_a(JSON::Any)
    response.raw.as_h?.should_not be_nil
    response.response_id.should eq("img-0.5")
    response.embeddings.size.should eq(1)
    response.embeddings.first.vec.should eq([0.5, 1.0])
    # The fold names the input: an image has no text, and its bytes must never
    # travel back in a response.
    response.embeddings.first.document.should eq(Crig::Embeddings.image_document(image))
  end

  it "refuses a reply that does not carry exactly one vector" do
    body = %({"id":"img-2","embeddings":{"float":[[0.5,1.0],[0.25,2.0]]},"meta":{"api_version":{"version":"1"},"billed_units":{"images":1}}})
    transport = CohereImageTransport.new(body)

    error = expect_raises(Crig::ProviderError) do
      Crig::Driver::Model.new(cohere_image_wire, transport).call([png_image])
    end
    error.message.to_s.should contain("1 image embedding")
  end
end
