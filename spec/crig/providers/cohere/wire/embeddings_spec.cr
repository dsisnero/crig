require "../../../../spec_helper"

# Cohere's text-embedding wire (upstream `providers/cohere/wire.rs::Embeddings`,
# #2538, #2548): `POST /v1/embed` with a batch of texts, the caller's or the
# model's width reported as metadata, and vectors the operation's fold pairs
# with the texts that were sent.
#
# The image-embedding half (upstream `ImageEmbeddings`) is registered in
# `plans/v43.md`: it needs the image-embedding operation and response the port
# has not built yet.
private alias EmbeddingsWire = Crig::Providers::Cohere::Wire::Embeddings
private alias EmbeddingsConfig = Crig::Providers::Cohere::CohereConfig

# A `/v1/embed` reply, shaped as the recorded cells are (`id`, `texts`,
# `embeddings`, and `meta.billed_units`), with two-element vectors in place of
# the recorded 1024-element ones.
COHERE_EMBED_BODY = %({"id":"b2e4b0f7-0000-0000-0000-000000000000","texts":["first","second"],"embeddings":[[0.5,-0.25],[0.125,0.0]],"meta":{"api_version":{"version":"1"},"billed_units":{"input_tokens":7,"search_units":0,"classifications":0,"images":0}}})

private def cohere_embeddings_wire(
  model : String = "embed-v4.0",
  ndims : Int32? = nil,
) : EmbeddingsWire
  EmbeddingsConfig.new("cohere-test-key").embedding(model, ndims)
end

# A transport that answers with one whole body and remembers what it was sent:
# an embedding request's body is what the cells about the route read.
private class CohereEmbedTransport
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

private def cohere_embed_transport(body : String) : CohereEmbedTransport
  CohereEmbedTransport.new(body)
end

private def cohere_embed(
  body : String,
  wire : EmbeddingsWire = cohere_embeddings_wire,
  documents : Array(String) = ["first", "second"],
) : Crig::Embeddings::EmbeddingResponse
  transport = cohere_embed_transport(body)
  Crig::Driver::Model.new(wire, transport).call(documents)
end

describe Crig::Providers::Cohere::Wire::Embeddings do
  it "addresses the embed route with the model, the texts and the input type" do
    transport = cohere_embed_transport(COHERE_EMBED_BODY)
    Crig::Driver::Model.new(cohere_embeddings_wire, transport).call(["first", "second"])

    request = transport.requests.first
    request.method.should eq("POST")
    request.resource.should eq("/v1/embed")
    request.headers["Authorization"].should eq("Bearer cohere-test-key")

    body = JSON.parse(String.new(transport.bodies.first))
    body["model"].as_s.should eq("embed-v4.0")
    body["texts"].as_a.map(&.as_s).should eq(["first", "second"])
    # Stored chunks are embedded for retrieval by default.
    body["input_type"].as_s.should eq("search_document")
    cohere_embeddings_wire.describe.name.should eq("cohere")
    cohere_embeddings_wire.describe.model.should eq("embed-v4.0")
  end

  it "embeds for the purpose the caller names" do
    transport = cohere_embed_transport(COHERE_EMBED_BODY)
    wire = cohere_embeddings_wire.with_input_type("search_query")
    Crig::Driver::Model.new(wire, transport).call(["first", "second"])

    JSON.parse(String.new(transport.bodies.first))["input_type"].as_s.should eq("search_query")
  end

  # upstream `an_embedding_wire_reports_the_models_published_width`
  it "reports the batch limit and the model's published width" do
    wire = cohere_embeddings_wire("embed-english-light-v3.0")

    wire.describe.capabilities.max_documents.should eq(96)
    wire.describe.capabilities.ndims.should eq(384)

    # A width the caller named wins over the model's table.
    named = cohere_embeddings_wire("embed-english-light-v3.0", 64)
    named.ndims.should eq(64)
    named.describe.capabilities.ndims.should eq(64)
    # A model the table does not know leaves the width unknown rather than
    # invented.
    cohere_embeddings_wire("some-unknown-embedding-model").describe.capabilities.ndims.should eq(0)
  end

  # upstream `an_embedding_reply_pairs_its_vectors_with_the_texts_that_were_sent`
  it "pairs the reply's vectors with the texts that were sent" do
    response = cohere_embed(COHERE_EMBED_BODY)

    response.embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
      {"first", [0.5, -0.25]},
      {"second", [0.125, 0.0]},
    ])
    response.usage.input_tokens.should eq(7)
    response.usage.total_tokens.should eq(7)
    response.response_id.should eq("b2e4b0f7-0000-0000-0000-000000000000")
  end

  # upstream `an_embedding_reply_keeps_its_whole_body_as_raw`
  it "keeps the reply's whole body as raw" do
    body = %({"id":"b2e4b0f7-0000-0000-0000-000000000000","texts":["first","second"],"embeddings":[[0.5,-0.25],[0.125,0.0]],"meta":{"api_version":{"version":"1"},"billed_units":{"input_tokens":7,"search_units":0,"classifications":0,"images":0}},"unmodeled":"kept"})

    response = cohere_embed(body)

    response.raw.should eq(JSON.parse(body))
    response.raw["unmodeled"].as_s.should eq("kept")
  end

  it "raises the error envelope Cohere answers a 200 with, keeping its body" do
    body = %({"message":"invalid api token"})

    error = expect_raises(Crig::ProviderError) do
      cohere_embed(body)
    end
    error.preserved_reply?.should be_true
    error.message.to_s.should contain("invalid api token")
  end
end
