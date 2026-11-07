require "../../spec_helper"

# A model the index can embed with, so instantiating it compiles.
private class WasmBoundsModel
  def embed_text(text : String) : Crig::Embeddings::Embedding
    Crig::Embeddings::Embedding.new(text, [0.5])
  end
end

# The vector-store traits' WASM bounds (upstream `vector_store::InsertDocuments`
# and `vector_store::VectorStoreIndex`, #2561): the port states the same
# guarantee by including the send/sync markers, which every implementor
# inherits. Crystal has no trait bounds, so the cells check the markers at
# compile time.
private STORE_INDEX_SEND      = {% if Crig::VectorStore::VectorStoreIndex.ancestors.includes?(Crig::WasmCompatSend) %} true {% else %} false {% end %}
private STORE_INDEX_SYNC      = {% if Crig::VectorStore::VectorStoreIndex.ancestors.includes?(Crig::WasmCompatSync) %} true {% else %} false {% end %}
private INSERT_DOCUMENTS_SEND = {% if Crig::VectorStore::InsertDocuments.ancestors.includes?(Crig::WasmCompatSend) %} true {% else %} false {% end %}
private INSERT_DOCUMENTS_SYNC = {% if Crig::VectorStore::InsertDocuments.ancestors.includes?(Crig::WasmCompatSync) %} true {% else %} false {% end %}
private IN_MEMORY_STORE_SEND  = {% if Crig::VectorStore::InMemoryVectorStore(String).ancestors.includes?(Crig::WasmCompatSend) %} true {% else %} false {% end %}
private IN_MEMORY_STORE_SYNC  = {% if Crig::VectorStore::InMemoryVectorStore(String).ancestors.includes?(Crig::WasmCompatSync) %} true {% else %} false {% end %}
private IN_MEMORY_INDEX_SEND  = {% if Crig::VectorStore::InMemoryVectorIndex(WasmBoundsModel, String).ancestors.includes?(Crig::WasmCompatSend) %} true {% else %} false {% end %}
private IN_MEMORY_INDEX_SYNC  = {% if Crig::VectorStore::InMemoryVectorIndex(WasmBoundsModel, String).ancestors.includes?(Crig::WasmCompatSync) %} true {% else %} false {% end %}

describe "vector-store WASM bounds" do
  it "marks both store traits with the send/sync guarantees" do
    STORE_INDEX_SEND.should be_true
    STORE_INDEX_SYNC.should be_true
    INSERT_DOCUMENTS_SEND.should be_true
    INSERT_DOCUMENTS_SYNC.should be_true
  end

  it "propagates the guarantees to the in-memory store and index" do
    IN_MEMORY_STORE_SEND.should be_true
    IN_MEMORY_STORE_SYNC.should be_true
    IN_MEMORY_INDEX_SEND.should be_true
    IN_MEMORY_INDEX_SYNC.should be_true
  end

  it "keeps the insert-documents contract on the in-memory store" do
    store = Crig::VectorStore::InMemoryVectorStore(String).new
    store.insert_documents([
      {"doc", Crig::OneOrMany(Crig::Embeddings::Embedding).one(
        Crig::Embeddings::Embedding.new("doc", [0.5]),
      )},
    ])
    store.len.should eq(1)
  end
end
