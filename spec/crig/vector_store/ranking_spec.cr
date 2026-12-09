require "../../spec_helper"

# Ports upstream `vector_store/in_memory_store/tests.rs`'s two finite-ranking
# cells: a document that owns both a strong finite embedding and a degenerate
# zero-magnitude (NaN) one must still be returned, ranked by the finite
# embedding — not dropped because a NaN score sorts as the maximum — while a
# document whose only embedding is degenerate is excluded outright.

# The fixed ten-dimension query vector upstream's `MockEmbeddings` replies with.
class FiniteRankingEmbeddingModel
  QUERY_VEC = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9]

  def embed_text(text : String) : Crig::Embeddings::Embedding
    Crig::Embeddings::Embedding.new(text, QUERY_VEC)
  end
end

describe "In-memory vector store ranking" do
  it "ranks a document by its best finite embedding" do
    embeddings = Crig::OneOrMany(Crig::Embeddings::Embedding).many([
      Crig::Embeddings::Embedding.new("good-chunk", FiniteRankingEmbeddingModel::QUERY_VEC),
      Crig::Embeddings::Embedding.new("empty-chunk", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
    ])
    index = Crig::InMemoryVectorStore(String).from_documents_with_ids([
      {"mixed", "mixed", embeddings},
    ]).index(FiniteRankingEmbeddingModel.new)

    results = index.top_n_ids(
      Crig::VectorSearchRequest.builder.query("q").samples(10).build,
    )

    results.size.should eq(1)
    results[0].id.should eq("mixed")
    results[0].score.finite?.should be_true
    results[0].score.should be_close(1.0, 1e-9)
  end

  it "excludes a document whose only embedding is non-finite" do
    finite = Crig::OneOrMany(Crig::Embeddings::Embedding).one(
      Crig::Embeddings::Embedding.new("good", FiniteRankingEmbeddingModel::QUERY_VEC),
    )
    degenerate = Crig::OneOrMany(Crig::Embeddings::Embedding).one(
      Crig::Embeddings::Embedding.new("degenerate", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
    )
    index = Crig::InMemoryVectorStore(String).from_documents_with_ids([
      {"good", "good", finite},
      {"degenerate", "degenerate", degenerate},
    ]).index(FiniteRankingEmbeddingModel.new)

    ids = index.top_n_ids(
      Crig::VectorSearchRequest.builder.query("q").samples(10).build,
    ).map(&.id)

    ids.should eq(["good"])
  end
end
