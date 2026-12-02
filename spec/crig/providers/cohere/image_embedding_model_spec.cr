require "../../../spec_helper"

describe Crig::Providers::Cohere::ImageEmbeddingModel do
  it "embeds supported image bytes as Cohere image data URLs" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({"embeddings":{"float":[[1,0.2]]}}))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }
    Fiber.yield

    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.image_embedding_model
    embedding = model.embed_image(Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8])

    model.max_documents.should eq(1)
    model.ndims.should eq(1024)
    embedding.document.should start_with("image/png;sha256=")
    embedding.vec.should eq([1.0, 0.2])
    requests.first["model"].as_s.should eq(Crig::Providers::Cohere::EMBED_ENGLISH_V3)
    requests.first["input_type"].as_s.should eq("image")
    requests.first["embedding_types"].as_a.map(&.as_s).should eq(["float"])
    requests.first["images"].as_a.first.as_s.should start_with("data:image/png;base64,")

    http_server.close
  end

  it "rejects unsupported and oversized image bytes before issuing requests" do
    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:1")
    model = client.image_embedding_model

    expect_raises(Crig::Embeddings::EmbeddingError, /PNG, JPEG, WebP, or GIF/) do
      model.embed_image(Bytes[1_u8, 2_u8, 3_u8])
    end
    expect_raises(Crig::Embeddings::EmbeddingError, /at most 5 MB/) do
      model.embed_image(Bytes.new(5_000_001, 0_u8))
    end
  end

  it "validates an entire image batch before sending the first request" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({"embeddings":{"float":[[0.1]]}}))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }
    Fiber.yield

    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.image_embedding_model
    png = Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8]

    expect_raises(Crig::Embeddings::EmbeddingError, /PNG, JPEG, WebP, or GIF/) do
      model.embed_images([png, Bytes[1_u8]])
    end
    requests.should be_empty

    http_server.close
  end

  it "recognizes every image format Cohere accepts" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({"embeddings":{"float":[[0.1]]}}))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }
    Fiber.yield

    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    model = client.image_embedding_model
    model.embed_images([
      Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8],
      Bytes[0xff_u8, 0xd8_u8, 0xff_u8],
      "GIF89a".to_slice,
      "RIFF\0\0\0\0WEBP".to_slice,
    ])

    requests.map { |request| request["images"].as_a.first.as_s.split(';').first }.should eq([
      "data:image/png",
      "data:image/jpeg",
      "data:image/gif",
      "data:image/webp",
    ])

    http_server.close
  end

  it "preserves Cohere error response status and body" do
    body = %({"message":"boom"})
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 503
      context.response.content_type = "application/json"
      context.response.print(body)
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }
    Fiber.yield

    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.image_embedding_model.embed_image(Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8])
    end

    error.kind.http_error?.should be_true
    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq(body)

    http_server.close
  end

  it "preserves a successful Cohere error envelope" do
    body = %({"message":"boom"})
    http_server = HTTP::Server.new do |context|
      context.response.content_type = "application/json"
      context.response.print(body)
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }
    Fiber.yield

    client = Crig::Providers::Cohere::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.image_embedding_model.embed_image(Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8])
    end

    error.kind.provider_response?.should be_true
    error.provider_response_status.should eq(200)
    error.provider_response_body.should eq(body)

    http_server.close
  end
end
