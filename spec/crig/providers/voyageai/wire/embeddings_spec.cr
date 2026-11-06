require "../../../../spec_helper"

# VoyageAI's embedding wire (upstream `providers/voyageai/wire.rs::Embeddings`,
# #2538, #2548): `POST /embeddings` with the texts, plus only the options a
# caller set — Voyage's server defaults are "field absent", so an unset option
# must not appear in the body.
private alias VoyageEmbeddings = Crig::Providers::VoyageAI::Wire::Embeddings
private alias VoyageConfig = Crig::Providers::VoyageAI::VoyageAiConfig

# `POST /embeddings`' reply shape, with two-element vectors in place of the
# 1024-element ones the models return.
VOYAGE_EMBED_BODY = %({"object":"list","data":[{"object":"embedding","embedding":[0.5,-0.25],"index":0},{"object":"embedding","embedding":[0.125,0.0],"index":1}],"model":"voyage-3.5","usage":{"total_tokens":9}})

# A transport that answers with one whole body and remembers what it was sent.
private class VoyageEmbedTransport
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

private def voyage_embeddings(
  model : String = "voyage-3.5",
  ndims : Int32? = nil,
) : VoyageEmbeddings
  VoyageConfig.new("voyage-test-key").embedding(model, ndims)
end

private def voyage_embed_body(wire : VoyageEmbeddings, texts : Array(String) = ["first"]) : JSON::Any
  encoded = wire.encode(texts, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes.not_nil!))
end

describe Crig::Providers::VoyageAI::Wire::Embeddings do
  it "addresses the embeddings route with the model and the texts" do
    wire = voyage_embeddings
    transport = VoyageEmbedTransport.new(VOYAGE_EMBED_BODY)
    Crig::Driver::Model.new(wire, transport).call(["first", "second"])

    request = transport.requests.first
    request.method.should eq("POST")
    # Voyage's API root already carries the version segment.
    request.resource.should eq("/v1/embeddings")
    request.headers["Authorization"].should eq("Bearer voyage-test-key")
    request.headers["Content-Type"].should eq("application/json")
    wire.describe.name.should eq("voyageai")
    wire.describe.model.should eq("voyage-3.5")
  end

  # upstream `an_unset_option_is_absent_from_the_request`
  it "sends only the options a caller set, and `false` is a value" do
    voyage_embed_body(voyage_embeddings).should eq(
      JSON.parse(%({"model":"voyage-3.5","input":["first"]}))
    )

    configured = voyage_embeddings
      .with_input_type("query")
      .with_truncation(false)
      .with_output_dimension(256)
    voyage_embed_body(configured).should eq(
      JSON.parse(%({"model":"voyage-3.5","input":["first"],"input_type":"query","truncation":false,"output_dimension":256}))
    )
  end

  # upstream `an_embedding_wire_reports_the_width_it_asked_for`
  it "reports the width it asked for" do
    wire = voyage_embeddings
    wire.describe.capabilities.max_documents.should eq(1_024)
    wire.describe.capabilities.ndims.should eq(1_024)

    # A vector store sizes its index from `ndims`, so asking Voyage for a
    # narrower vector changes what the wire reports.
    narrow = wire.with_output_dimension(256)
    narrow.ndims.should eq(256)
    narrow.describe.capabilities.ndims.should eq(256)
  end

  # upstream `an_embedding_reply_pairs_its_vectors_with_the_texts_that_were_sent`
  it "pairs the reply's vectors with the texts that were sent" do
    transport = VoyageEmbedTransport.new(VOYAGE_EMBED_BODY)
    response = Crig::Driver::Model.new(voyage_embeddings, transport).call(["first", "second"])

    response.embeddings.map { |embedding| {embedding.document, embedding.vec} }.should eq([
      {"first", [0.5, -0.25]},
      {"second", [0.125, 0.0]},
    ])
    response.model.should eq("voyage-3.5")
    # Voyage reports one counter; every token of an embedding is input.
    response.usage.input_tokens.should eq(9)
    response.usage.total_tokens.should eq(9)
    response.usage.output_tokens.should be_nil
  end

  # upstream `an_embedding_reply_keeps_its_whole_body_as_raw`
  it "keeps the reply's whole body as raw" do
    body = %({"object":"list","data":[{"object":"embedding","embedding":[0.5,-0.25],"index":0}],"model":"voyage-3.5","usage":{"total_tokens":9},"unmodeled":"kept"})
    transport = VoyageEmbedTransport.new(body)

    response = Crig::Driver::Model.new(voyage_embeddings, transport).call(["first"])

    response.raw.should eq(JSON.parse(body))
    response.raw["unmodeled"].as_s.should eq("kept")
  end

  it "sends no credential sentinel from a reloaded configuration" do
    reloaded = VoyageConfig.from_json(VoyageConfig.new("voyage-live-do-not-leak").to_json)
    encoded = VoyageConfig.new(reloaded.api_key, reloaded.base_url)
      .embedding("voyage-3.5")
      .encode(["first"], Crig::Wire::Mode::Unary)

    encoded.request.headers["Authorization"].should eq("Bearer ")
    encoded.request.headers["Authorization"].should_not contain("redacted")
  end
end
