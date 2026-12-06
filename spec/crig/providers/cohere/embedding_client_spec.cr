require "../../../spec_helper"

# The pinned embedding client surface (upstream `client/cohere.rs::embedding` and
# `image_embedding`): the wires bound to the client's transport, so a host does
# not hand-roll `/v1/embed`.
private alias CcCohere = Crig::Providers::Cohere

private COHERE_CLIENT_EMBED_REPLY = %({"id":"embed_123","texts":["alpha","beta"],) +
                                    %("embeddings":[[0.1,0.2],[0.3,0.4]],) +
                                    %("meta":{"api_version":{"version":"1"},) +
                                    %("billed_units":{"input_tokens":4}}})
private COHERE_CLIENT_IMAGE_REPLY = %({"id":"image_123","embeddings":{"float":[[0.5,0.25]]},) +
                                    %("meta":{"api_version":{"version":"1"},) +
                                    %("billed_units":{"images":1}}})

describe "Cohere's embedding client" do
  it "embeds texts through /v1/embed on the client's transport" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(COHERE_CLIENT_EMBED_REPLY)
    end
    raise "localhost required" unless server
    begin
      client = CcCohere::Client.new("test-key", server.base_url)
      model = client.embedding(CcCohere::EMBED_ENGLISH_LIGHT_V3)

      # The width is the model's published one; the batch limit is Cohere's.
      model.capabilities.max_documents.should eq(96)
      model.capabilities.ndims.should eq(384)

      response = model.call(["alpha", "beta"])
      response.embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
        {"alpha", [0.1, 0.2]},
        {"beta", [0.3, 0.4]},
      ])
      response.usage.input_tokens.should eq(4)
      response.response_id.should eq("embed_123")

      request = server.requests.first
      request.method.should eq("POST")
      request.path.should eq("/v1/embed")
      request.headers["Authorization"].should eq("Bearer test-key")
      sent = JSON.parse(request.body)
      sent["model"].as_s.should eq(CcCohere::EMBED_ENGLISH_LIGHT_V3)
      sent["texts"].as_a.map(&.as_s).should eq(["alpha", "beta"])
      # Stored chunks are embedded for retrieval by default.
      sent["input_type"].as_s.should eq("search_document")
    ensure
      server.close
    end
  end

  it "embeds for the purpose the wire names" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(COHERE_CLIENT_EMBED_REPLY)
    end
    raise "localhost required" unless server
    begin
      client = CcCohere::Client.new("test-key", server.base_url)
      model = client.embedding(CcCohere::EMBED_ENGLISH_V3)
      query = Crig::Driver::Model.new(
        model.wire.with_input_type("search_query"),
        model.transport,
      )

      query.call(["alpha", "beta"])

      JSON.parse(server.requests.last.body)["input_type"].as_s.should eq("search_query")
    ensure
      server.close
    end
  end

  it "embeds one image through the fixed image wire" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(COHERE_CLIENT_IMAGE_REPLY)
    end
    raise "localhost required" unless server
    begin
      client = CcCohere::Client.new("test-key", server.base_url)
      model = client.image_embedding
      model.capabilities.max_documents.should eq(1)
      model.capabilities.ndims.should eq(1024)

      png = Bytes[0x89_u8, 0x50_u8, 0x4e_u8, 0x47_u8, 0x0d_u8, 0x0a_u8, 0x1a_u8, 0x0a_u8]
      response = model.call([png])
      response.embeddings.map(&.vec).should eq([[0.5, 0.25]])
      response.model.should eq(CcCohere::EMBED_ENGLISH_V3)
      response.response_id.should eq("image_123")

      sent = JSON.parse(server.requests.last.body)
      sent["model"].as_s.should eq(CcCohere::EMBED_ENGLISH_V3)
      sent["input_type"].as_s.should eq("image")
      sent["embedding_types"].as_a.map(&.as_s).should eq(["float"])
      sent["images"].as_a.first.as_s.should start_with("data:image/png;base64,")
    ensure
      server.close
    end
  end
end
