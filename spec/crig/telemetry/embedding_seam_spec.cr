require "../../spec_helper"

# The embedding seam (upstream `telemetry/tests.rs`'s
# `embedding_seam_and_vector_search_record_on_the_span`): an embedding records on
# its canonical span, and a vector search's query embeds through the *same* seam —
# so a store backed by a wire-driven embedding model records both.
#
# Upstream can hand any `Model<Embeddings>` to `index(...)` because the wire
# implements the embedding-model trait. The port's in-memory index asks its model
# for `embed_text`, so a `Driver::Model` over an embeddings wire states those
# conveniences too (they are the operation's request/response, nothing new).
private alias Embeddings = Crig::Embeddings

private def embedding_reply : String
  %({"object":"list","model":"text-embedding-3-small",) +
    %("usage":{"prompt_tokens":4,"total_tokens":4},) +
    %("data":[{"object":"embedding","index":0,"embedding":[0.1,0.2]}]})
end

private def embedding_model : Crig::Driver::Model(Crig::Providers::OpenAI::Wire::Embeddings, WireSpecLocalTransport)
  Crig::Driver::Model.new(
    Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key")
      .embedding("text-embedding-3-small", 2),
    WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(embedding_reply)],
      document: JSON.parse(embedding_reply),
    ),
  )
end

private def embedding_store : Crig::VectorStore::InMemoryVectorStore(String)
  Crig::VectorStore::InMemoryVectorStore(String).from_documents([
    {"doc", Crig::OneOrMany(Embeddings::Embedding).one(Embeddings::Embedding.new("doc", [0.1, 0.2]))},
  ])
end

describe "the embedding seam (upstream telemetry)" do
  it "answers the embedding-model conveniences from the operation" do
    model = embedding_model

    model.embed_text("hello").document.should eq("hello")
    model.embed_texts(["hello"]).size.should eq(1)
    model.embed_text_with_usage("hello").usage.input_tokens.should eq(4)
    # What the wire reports about itself, which a store reads before batching.
    # The wire declares the shared default batch ceiling and the width asked for.
    model.max_documents.should eq(1024)
    model.ndims.should eq(2)
  end

  it "records a direct embed and a vector search's query on the span" do
    subscriber = with_span_capture do |_capture|
      model = embedding_model
      response = model.call(["hello"])
      response.usage.input_tokens.should eq(4)

      # The store embeds the query through the same model, so the search is
      # instrumented exactly as the direct call was.
      index = embedding_store.index(model)
      hits = index.top_n(Crig::VectorSearchRequest.builder.query("hello").samples(1).build, String)
      hits.size.should eq(1)
    end

    # The span is the embeddings one, and both replies land on it: the
    # operation's name and provider are creation attributes, the reply's facts
    # are recorded.
    subscriber.records.should contain({"embeddings", "gen_ai.response.model", "text-embedding-3-small"})
    subscriber.records.should contain({"embeddings", "gen_ai.usage.input_tokens", "4"})

    opened = subscriber.spans.map { |(attributes, _id)| SpanCaptureSubscriber.initial_values(attributes) }
    opened.size.should eq(2)
    opened.each do |initial|
      initial["gen_ai.operation.name"].should eq("embeddings")
      initial["gen_ai.provider.name"].should eq("openai")
    end

    # Two embeds ran — the direct call and the search's query — and both hit the
    # instrumented seam.
    usage_records = subscriber.records.count { |(_, field, _)| field == "gen_ai.usage.input_tokens" }
    usage_records.should eq(2)
  end
end
