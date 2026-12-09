require "../../spec_helper"

# Upstream `vector_store/in_memory_store/tests.rs`: a stored payload needs no
# equality, ordering, cloning or default implementation of its own. The ranking
# key is the score and the document id, so the store never compares payloads —
# the type below refuses to be compared at all.
private struct UnequalProduct
  include JSON::Serializable

  getter price : Float64

  def initialize(@price : Float64)
  end

  def ==(other : self) : Bool
    raise "a stored payload must never be compared"
  end
end

private def unequal_embeddings(price : Float64) : Crig::OneOrMany(Crig::Embeddings::Embedding)
  Crig::OneOrMany(Crig::Embeddings::Embedding).one(
    Crig::Embeddings::Embedding.new(
      "price #{price}",
      [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9],
    ),
  )
end

private def unequal_product(price : Float64) : Tuple(UnequalProduct, Crig::OneOrMany(Crig::Embeddings::Embedding))
  {UnequalProduct.new(price), unequal_embeddings(price)}
end

# The ten-dimension query vector the upstream mock embeds a prompt into.
private class PayloadContractEmbeddingModel
  include Crig::Embeddings::EmbeddingModel

  def initialize(@vec : Array(Float64))
  end

  def max_documents : Int32
    2
  end

  def ndims : Int32
    10
  end

  def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
    texts.map { |text| Crig::Embeddings::Embedding.new(text, @vec) }
  end
end

describe "a vector store payload's contract" do
  # Upstream `non_equality_documents_support_default_and_constructors`.
  it "supports the default store and every constructor without equality" do
    empty = Crig::InMemoryVectorStore(UnequalProduct).new
    empty.empty?.should be_true
    empty.index_strategy.brute_force?.should be_true

    Crig::InMemoryVectorStoreBuilder(UnequalProduct).new.build.empty?.should be_true

    automatic = Crig::InMemoryVectorStore(UnequalProduct).from_documents([unequal_product(1.5)])
    automatic.add_documents([unequal_product(2.5)])
    automatic.len.should eq(2)

    explicit = Crig::InMemoryVectorStore(UnequalProduct).from_documents_with_ids([
      {"sale", UnequalProduct.new(3.5), unequal_embeddings(3.5)},
    ])
    explicit.add_documents_with_ids([{"sale", UnequalProduct.new(4.5), unequal_embeddings(4.5)}])
    explicit.len.should eq(1)
    explicit.embeddings["sale"][0].price.should eq(4.5)
  end

  # Upstream `custom_ids_accept_captured_mutable_state`: the callback runs once
  # per document in input order and may capture and mutate state.
  it "accepts a captured, mutable id callback" do
    namespace = "catalog"
    counter = 0
    id = ->(product : UnequalProduct) do
      counter += 1
      "#{namespace}:#{counter}:#{product.price}"
    end

    store = Crig::InMemoryVectorStore(UnequalProduct).from_documents_with_id_f(
      [unequal_product(1.5), unequal_product(2.5)],
    ) { |product| id.call(product) }
    store.add_documents_with_id_f([unequal_product(3.5)]) { |product| id.call(product) }
    store.add_documents_with_id_f([] of Tuple(UnequalProduct, Crig::OneOrMany(Crig::Embeddings::Embedding))) { |product| id.call(product) }

    counter.should eq(3)
    store.len.should eq(3)
    {"catalog:1:1.5" => 1.5, "catalog:2:2.5" => 2.5, "catalog:3:3.5" => 3.5}.each do |id, price|
      store.embeddings[id][0].price.should eq(price)
    end
  end

  # Upstream `ranking_equality_uses_only_score_and_id`: a hit's key is its score
  # and id. The payload never decides equality or order, and the eviction order
  # is ascending score then descending id.
  it "ranks on the score and the id alone" do
    first = Crig::VectorStore::SearchResult(UnequalProduct).new(1.0, "a", UnequalProduct.new(1.5))
    same_key = Crig::VectorStore::SearchResult(UnequalProduct).new(1.0, "a", UnequalProduct.new(2.5))
    other_key = Crig::VectorStore::SearchResult(UnequalProduct).new(1.0, "b", UnequalProduct.new(1.5))
    lower_score = Crig::VectorStore::SearchResult(UnequalProduct).new(0.5, "a", UnequalProduct.new(1.5))

    {same_key, other_key, lower_score}.each do |other|
      (first == other).should eq((first <=> other) == 0)
    end
    (first == same_key).should be_true
    (first > other_key).should be_true
    (first > lower_score).should be_true
  end

  # Upstream `non_equality_documents_support_search_and_filters`: both index
  # strategies answer, a filter and a threshold apply, and the tie order is the
  # id's.
  it "searches and filters without equality, on both strategies" do
    query_vector = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9]
    model = PayloadContractEmbeddingModel.new(query_vector)

    [Crig::IndexStrategy.brute_force, Crig::IndexStrategy.lsh(5, 10)].each do |strategy|
      store = Crig::InMemoryVectorStore(UnequalProduct).builder
        .index_strategy(strategy)
        .documents([unequal_product(1.5), unequal_product(2.5)])
        .documents_with_ids([{"sale", UnequalProduct.new(3.5), unequal_embeddings(3.5)}])
        .build
      store.add_documents([unequal_product(4.5)])
      store.lsh_index.should_not be_nil if strategy.lsh?

      index = store.index(model)
      request = Crig::VectorSearchRequest.builder
        .query("product")
        .samples(2)
        .threshold(0.9)
        .filter(Crig::Filter.gt("price", JSON.parse("2.0")))
        .build

      documents = index.top_n(request, UnequalProduct)
      ids = index.top_n_ids(request)

      documents.size.should eq(2)
      ids.size.should eq(2)
      {"doc1" => 2.5, "doc3" => 4.5}.to_a.each_with_index do |(id, price), position|
        documents[position].id.should eq(id)
        documents[position].document.price.should eq(price)
        ids[position].id.should eq(id)
        documents[position].score.should be >= 0.9
        documents[position].score.should eq(ids[position].score)
      end
    end
  end
end
