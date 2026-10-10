require "../../spec_helper"

# Ports upstream `vector_store/in_memory_store/tests.rs` determinism coverage:
# generated `doc{n}` ids must skip occupied ids, and equal-score ordering must
# be cut off by ascending id regardless of candidate/insertion order.

def generated_embedding(text : String) : Crig::Embeddings::Embedding
  Crig::Embeddings::Embedding.new(text, [1.0, 0.0])
end

def generated_id_document(text : String) : {String, Crig::OneOrMany(Crig::Embeddings::Embedding)}
  {text, Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding(text))}
end

def assert_generated_id_documents(
  store : Crig::InMemoryVectorStore(String),
  expected : Array(Tuple(String, String)),
) : Nil
  store.len.should eq(expected.size)

  expected.each do |id, text|
    entry = store.embeddings[id]?
    entry.should_not be_nil
    document, embeddings = entry.not_nil!
    document.should eq(text)
    embeddings.first.document.should eq(text)
    embeddings.first.vec.should eq([1.0, 0.0])
  end

  if store.index_strategy.lsh?
    store.lsh_index.should_not be_nil
  end

  results = store.vector_search(generated_embedding("query"), expected.size, nil, nil)
    .map { |result| {result.id, result.document} }
    .sort
  expected_results = expected.map { |id, text| {id, text} }.sort
  results.should eq(expected_results)
end

class FixedQueryEmbeddingModel
  def embed_text(text : String) : Crig::Embeddings::Embedding
    Crig::Embeddings::Embedding.new(text, [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9])
  end
end

describe "In-memory vector store determinism" do
  it "keeps the equal-score cutoff independent of candidate order" do
    query_vec = [1.0, 1.0]
    query = Crig::Embeddings::Embedding.new("query", query_vec)
    build_store = ->(order : Array(String)) {
      Crig::InMemoryVectorStore(String).from_documents_with_ids(
        order.map do |id|
          {
            id,
            id,
            Crig::OneOrMany(Crig::Embeddings::Embedding).one(
              Crig::Embeddings::Embedding.new(id, query_vec),
            ),
          }
        end,
      )
    }

    ["abc", "cba", "bac", "acb"].each do |order|
      store = build_store.call(order.chars.map(&.to_s))
      (0..3).each do |n|
        selected = store.vector_search(query, n, nil, nil).map(&.id)
        selected.should eq(["a", "b", "c"].first(n)), "cutoff #{n}, input #{order}"
      end
    end
  end

  it "preserves existing documents when generating ids via add_documents" do
    explicit = [
      {"doc0", "gap"},
      {"doc7", "seven"},
      {"doc8", "eight"},
      {"doc10", "ten"},
      {"custom", "custom document"},
    ]

    [Crig::IndexStrategy.brute_force, Crig::IndexStrategy.lsh(5, 10)].each do |strategy|
      store = Crig::InMemoryVectorStore(String).builder
        .index_strategy(strategy)
        .documents_with_ids([
          {
            "doc1",
            "original",
            Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding("original")),
          },
        ])
        .build

      store.add_documents([generated_id_document("first"), generated_id_document("second")])
      assert_generated_id_documents(store, [
        {"doc1", "original"},
        {"doc2", "first"},
        {"doc3", "second"},
      ])

      store.add_documents_with_ids(
        explicit.map do |id, text|
          {id, text, Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding(text))}
        end,
      )
      store.add_documents([generated_id_document("third"), generated_id_document("fourth")])
      store.add_documents([generated_id_document("fifth"), generated_id_document("sixth")])
      store.add_documents([] of Tuple(String, Crig::OneOrMany(Crig::Embeddings::Embedding)))

      expected = [
        {"doc1", "original"},
        {"doc2", "first"},
        {"doc3", "second"},
        {"doc9", "third"},
        {"doc11", "fourth"},
        {"doc12", "fifth"},
        {"doc13", "sixth"},
      ] + explicit
      assert_generated_id_documents(store, expected)

      store.add_documents_with_ids([
        {"doc1", "replacement", Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding("replacement"))},
      ])
      expected = expected.reject { |id, _| id == "doc1" } + [{"doc1", "replacement"}]
      assert_generated_id_documents(store, expected)

      store.add_documents_with_id_f([generated_id_document("function replacement")]) { |_| "doc1" }
      expected = expected.reject { |id, _| id == "doc1" } + [{"doc1", "function replacement"}]
      assert_generated_id_documents(store, expected)
    end
  end

  it "preserves existing documents when generating ids via the builder" do
    explicit = [
      {"doc0", "gap"},
      {"doc7", "seven"},
      {"doc8", "eight"},
      {"doc10", "ten"},
      {"custom", "custom document"},
    ]

    [Crig::IndexStrategy.brute_force, Crig::IndexStrategy.lsh(5, 10)].each do |strategy|
      store = Crig::InMemoryVectorStore(String).builder
        .index_strategy(strategy)
        .documents_with_ids([
          {
            "doc1",
            "original",
            Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding("original")),
          },
        ])
        .documents([generated_id_document("first"), generated_id_document("second")])
        .documents_with_ids(
          explicit.map do |id, text|
            {id, text, Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding(text))}
          end,
        )
        .documents([generated_id_document("third"), generated_id_document("fourth")])
        .documents([generated_id_document("fifth"), generated_id_document("sixth")])
        .documents([] of Tuple(String, Crig::OneOrMany(Crig::Embeddings::Embedding)))
        .build

      expected = [
        {"doc1", "original"},
        {"doc2", "first"},
        {"doc3", "second"},
        {"doc9", "third"},
        {"doc11", "fourth"},
        {"doc12", "fifth"},
        {"doc13", "sixth"},
      ] + explicit
      assert_generated_id_documents(store, expected)

      rebuilt = Crig::InMemoryVectorStore(String).builder
        .index_strategy(store.index_strategy)
        .documents_with_ids(
          store.iter.map { |(id, (document, embeddings))| {id, document, embeddings} },
        )
        .documents_with_ids([
          {
            "doc1",
            "replacement",
            Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding("replacement")),
          },
          {
            "doc2",
            "generated replacement",
            Crig::OneOrMany(Crig::Embeddings::Embedding).one(generated_embedding("generated replacement")),
          },
        ])
        .build

      expected = expected.reject { |id, _| id == "doc1" || id == "doc2" } + [
        {"doc1", "replacement"},
        {"doc2", "generated replacement"},
      ]
      assert_generated_id_documents(rebuilt, expected)
    end
  end

  it "returns documents best first, ties by id" do
    query_vec = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9]
    far_vec = query_vec.reverse
    embed = ->(doc : String, vec : Array(Float64)) {
      Crig::OneOrMany(Crig::Embeddings::Embedding).one(Crig::Embeddings::Embedding.new(doc, vec))
    }

    8.times do
      index = Crig::InMemoryVectorStore(String).from_documents_with_ids([
        {"c", "c", embed.call("c", query_vec)},
        {"a", "a", embed.call("a", query_vec)},
        {"z", "z", embed.call("z", far_vec)},
        {"b", "b", embed.call("b", query_vec)},
      ]).index(FixedQueryEmbeddingModel.new)

      request = Crig::VectorSearchRequest.builder.query("q").samples(10).build
      ids = index.top_n_ids(request).map(&.[1])
      ids.should eq(["a", "b", "c", "z"])
    end
  end
end
