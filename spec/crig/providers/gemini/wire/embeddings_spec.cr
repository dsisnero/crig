require "../../../../spec_helper"

# Gemini's batch embedding endpoint (upstream `providers/gemini/embedding.rs`,
# #2538): `POST /v1beta/models/{model}:batchEmbedContents`, authenticated by the
# `key` query parameter the GenerateContent family uses, answering one vector per
# document in request order.
#
# The wire resolves `output_dimensionality` itself — the model's published width
# when the caller named none, `768` for a model this build has never heard of —
# because every document in the batch carries it unconditionally.
#
# A `values`-less vector (`test_embedding_values_deserializes_without_empty_values_field`)
# is already ported on its own: `spec/crig/providers/gemini/embedding_values_spec.cr`
# (commit 88a35a1), so it is not repeated here.
private alias GeminiEmbeddingWire = Crig::Providers::Gemini::Wire::Embeddings

private def gemini_config : Crig::Providers::Gemini::GeminiConfig
  Crig::Providers::Gemini::GeminiConfig.new("test-key")
end

# A reply in the shape `batchEmbedContents` sends: one `values` array per vector,
# no usage and no identity (the driver attaches the raw body).
private def gemini_embedding_reply(vectors : Array(Array(Float64))) : String
  JSON.build do |json|
    json.object do
      json.field "embeddings" do
        json.array do
          vectors.each do |vector|
            json.object do
              json.field "values" do
                json.array { vector.each { |value| json.number(value) } }
              end
            end
          end
        end
      end
    end
  end
end

# The three short vectors the fold cell sends: the recording's are 256 wide, and
# the cell pins the shape — one vector per document, in order, with the values it
# carried — without carrying 8 KB of floats.
private def gemini_vectors : Array(Array(Float64))
  [
    [-0.5, 0.25, 1.5, -2.0],
    [0.125, -0.75, 2.0, 0.5],
    [3.0, -1.0, 0.0, 0.75],
  ]
end

private def gemini_documents : Array(String)
  [
    "Rust values memory safety and predictable performance.",
    "Streaming responses arrive incrementally instead of all at once.",
    "Embeddings turn text into numeric vectors for similarity search.",
  ]
end

describe GeminiEmbeddingWire do
  it "names the published widths of the embedding models it knows" do
    Crig::Providers::Gemini::EMBEDDING_001.should eq("gemini-embedding-001")
    Crig::Providers::Gemini::EMBEDDING_004.should eq("text-embedding-004")

    GeminiEmbeddingWire.default_ndims(Crig::Providers::Gemini::EMBEDDING_001).should eq(3072)
    GeminiEmbeddingWire.default_ndims(Crig::Providers::Gemini::EMBEDDING_004).should eq(768)
    GeminiEmbeddingWire.default_ndims("unknown-model").should be_nil
  end

  it "takes the model's width when the caller names none" do
    gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_001, nil).ndims.should eq(3072)
    gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_004, nil).ndims.should eq(768)
    # A model this build has never heard of still gets a dimensionality.
    gemini_config.embedding("some-future-model", nil).ndims.should eq(768)
  end

  it "lets an explicit width outrank the model's default" do
    gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_001, 256).ndims.should eq(256)
  end

  it "reports the provider, the model and the batch ceiling" do
    described = gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_001, nil).describe

    described.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    described.model.should eq(Crig::Providers::Gemini::EMBEDDING_001)
    described.capabilities.should eq(
      Crig::Wire::Capabilities.embedding(1024, 3072),
    )
  end

  it "encodes the recorded batch" do
    encoded = gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_001, nil)
      .encode(["Hello, world!", "Goodbye, world!"], Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("POST")
    encoded.request.resource.should eq(
      "/v1beta/models/gemini-embedding-001:batchEmbedContents?key=test-key",
    )
    encoded.request.headers["Content-Type"].should eq("application/json")

    # Compared as documents: an object's key order is not the wire's contract.
    recorded = %({"requests":[
      {"content":{"parts":[{"text":"Hello, world!"}]},"model":"models/gemini-embedding-001","output_dimensionality":3072},
      {"content":{"parts":[{"text":"Goodbye, world!"}]},"model":"models/gemini-embedding-001","output_dimensionality":3072}
    ]})
    JSON.parse(String.new(encoded.body.bytes.not_nil!)).should eq(JSON.parse(recorded))
  end

  it "folds a reply into the batch's vectors in input order" do
    reply = gemini_embedding_reply(gemini_vectors)
    model = Crig::Driver::Model.new(
      gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_001, nil),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)], document: JSON.parse(reply)),
    )

    response = model.call(gemini_documents)

    response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    # The document each vector belongs to is not on the wire: the fold pairs the
    # batch back on by position.
    response.embeddings.map(&.document).should eq(gemini_documents)
    response.embeddings.map(&.vec.size).should eq([4, 4, 4])
    response.embeddings.map(&.vec.first).should eq([-0.5, 0.125, 3.0])
    response.embeddings.map(&.vec.last).should eq([-2.0, 0.5, 0.75])
  end

  it "reports a reply that carries no embeddings as the provider's failure" do
    reply = %({"error":{"code":400,"message":"bad key"}})
    model = Crig::Driver::Model.new(
      gemini_config.embedding(Crig::Providers::Gemini::EMBEDDING_001, nil),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)], document: JSON.parse(reply)),
    )

    # Gemini answers a failed batch with a 200 and an error envelope. Upstream's
    # classifier knows only the `embeddings` marker, so the envelope is an
    # unmodeled payload and the reply ends without an end: truncated, as upstream
    # reports it too.
    error = expect_raises(Crig::ProviderError) { model.call(gemini_documents) }
    error.truncated?.should be_true
    error.report.message.should contain("the reply ended before the provider ended it")
  end

  it "drives the wire from the client's embedding door" do
    reply = gemini_embedding_reply(gemini_vectors)
    requests = [] of HTTP::Request
    bodies = [] of String
    server = HTTP::Server.new do |context|
      requests << context.request
      bodies << (context.request.body.try(&.gets_to_end) || "")
      context.response.content_type = "application/json"
      context.response.print(reply)
    end
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    Fiber.yield
    client = Crig::Providers::Gemini::Client.new("gemini-key", "http://127.0.0.1:#{address.port}")
    begin
      model = client.embedding(Crig::Providers::Gemini::EMBEDDING_001, 8)
      model.name.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
      model.id.should eq(Crig::Providers::Gemini::EMBEDDING_001)
      vectors = model.embed_texts(gemini_documents)

      vectors.map(&.document).should eq(gemini_documents)
      vectors.map(&.vec.size).should eq([4, 4, 4])

      # The wire's own route, credential and body — not the legacy client's.
      request = requests.first
      request.resource.should contain(":batchEmbedContents")
      request.resource.should contain("key=gemini-key")
      request.headers["Content-Type"].should eq("application/json")
      JSON.parse(bodies.first).as_h["requests"].as_a.each do |batch|
        batch.as_h["output_dimensionality"].as_i.should eq(8)
      end
    ensure
      server.close
    end
  end
end
