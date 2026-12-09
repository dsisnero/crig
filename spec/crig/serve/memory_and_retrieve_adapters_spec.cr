require "../../spec_helper"

# A conversation memory and a vector-store index as handlers (upstream
# `serve/adapters.rs`'s `MemoryAdapter` and `RetrieveAdapter`, #2538): the effect's
# operation reaches the backend it is bound to, and each backend can be served
# under a label so a host runs several on one bus.
private alias MemAdapter = Crig::Serve::MemoryAdapter
private alias RetrAdapter = Crig::Serve::RetrieveAdapter
private alias MemAdapterDispatch = Crig::Serve::Dispatch
private alias MemAdapterId = Crig::Effect::EffectId
private alias MemAdapterKind = Crig::Effect::EffectKind
private alias MemOperation = Crig::Effect::MemoryOp
private alias RetrieveOperation = Crig::Effect::RetrieveQuery
private alias AdapterSearchRequest = Crig::VectorStore::VectorSearchRequest(Crig::VectorStore::Filter(JSON::Any))

# A vector-store index the spec scripts: the scored search and the id-only one
# answer canned results, so the adapter's two arms are what the cells read.
private class AdapterSpecIndex
  include Crig::VectorStore::VectorStoreIndex(String, String)

  def top_n_results(request : Crig::VectorStore::VectorSearchRequest) : Array(Crig::VectorSearchResult(JSON::Any))
    [
      Crig::VectorSearchResult(JSON::Any).new(0.9, "a", JSON.parse(%({"text":"first"}))),
      Crig::VectorSearchResult(JSON::Any).new(0.2, "b", JSON.parse(%({"text":"second"}))),
    ]
  end

  def top_n_ids(request : Crig::VectorStore::VectorSearchRequest) : Array(Crig::VectorSearchIdResult)
    [Crig::VectorSearchIdResult.new(0.9, "a"), Crig::VectorSearchIdResult.new(0.2, "b")]
  end
end

private def adapter_dispatch : MemAdapterDispatch
  MemAdapterDispatch.new(MemAdapterId.from_raw(1_u64), false)
end

private def adapter_search_request : AdapterSearchRequest
  AdapterSearchRequest.new("closest", 2_u64)
end

private def adapter_outcome(reply : Crig::Serve::Reply) : Crig::Effect::Outcome
  reply.into_outcome.as(Crig::Effect::Outcome)
end

describe Crig::Serve::MemoryAdapter do
  it "answers every memory operation under the bare key" do
    memory = Crig::Memory::InMemoryConversationMemory.new
    adapter = MemAdapter.new(memory)

    descriptor = adapter.descriptor
    descriptor.key.as_str.should eq("memory")
    descriptor.family.kind.memory?.should be_true

    conversation = Crig::ConversationId.from("c1")
    appended = adapter_outcome(
      adapter.serve(
        MemAdapterKind.memory(
          MemOperation.append(conversation, [Crig::Completion::Message.user("hi")]),
        ),
        adapter_dispatch,
      ),
    )
    appended.kind.memory?.should be_true
    appended.memory.try(&.kind.appended?).should be_true

    loaded = adapter_outcome(
      adapter.serve(MemAdapterKind.memory(MemOperation.load(conversation)), adapter_dispatch),
    )
    loaded.memory.try(&.messages).try(&.size).should eq(1)

    cleared = adapter_outcome(
      adapter.serve(MemAdapterKind.memory(MemOperation.clear(conversation)), adapter_dispatch),
    )
    cleared.memory.try(&.kind.cleared?).should be_true
    # The clear reached the backend, not just the answer.
    adapter_outcome(
      adapter.serve(MemAdapterKind.memory(MemOperation.load(conversation)), adapter_dispatch),
    ).memory.try(&.messages).try(&.size).should eq(0)
  end

  # A host runs several backends on one bus and dispatches to each by key.
  it "serves a labelled backend under its own key" do
    memory = Crig::Memory::InMemoryConversationMemory.new
    adapter = MemAdapter.labelled("tenant", memory)

    adapter.descriptor.key.as_str.should eq("memory:tenant")
    adapter.memory.should be(memory)
  end

  it "refuses an effect of another family" do
    adapter = MemAdapter.new(Crig::Memory::InMemoryConversationMemory.new)

    report = adapter.serve(
      MemAdapterKind.custom("other", JSON.parse(%(null))),
      adapter_dispatch,
    ).into_outcome.as(Crig::ErrorReport)

    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a memory handler cannot serve a `other` effect")
  end
end

describe Crig::Serve::RetrieveAdapter do
  it "answers a scored search under the bare key" do
    index = AdapterSpecIndex.new
    adapter = RetrAdapter.new(index)

    descriptor = adapter.descriptor
    descriptor.key.as_str.should eq("retrieve")
    descriptor.family.kind.retrieve?.should be_true

    answer = adapter_outcome(
      adapter.serve(
        MemAdapterKind.retrieve(RetrieveOperation.top_n(adapter_search_request)),
        adapter_dispatch,
      ),
    )

    answer.kind.documents?.should be_true
    documents = answer.documents
    raise "expected retrieved documents" unless documents
    # The scored form keeps the score, the id and the document.
    documents.scored.try(&.size).should eq(2)
    documents.scored.try(&.first).try(&.[1]).should eq("a")
  end

  it "answers an id-only search" do
    adapter = RetrAdapter.new(AdapterSpecIndex.new)

    answer = adapter_outcome(
      adapter.serve(
        MemAdapterKind.retrieve(RetrieveOperation.top_n_ids(adapter_search_request)),
        adapter_dispatch,
      ),
    )

    documents = answer.documents
    raise "expected retrieved documents" unless documents
    documents.ids.try(&.map(&.[1])).should eq(["a", "b"])
  end

  it "serves a labelled index under its own key" do
    index = AdapterSpecIndex.new
    adapter = RetrAdapter.labelled("docs", index)

    adapter.descriptor.key.as_str.should eq("retrieve:docs")
    adapter.index.should be(index)
  end

  it "refuses an effect of another family" do
    adapter = RetrAdapter.new(AdapterSpecIndex.new)

    report = adapter.serve(
      MemAdapterKind.custom("other", JSON.parse(%(null))),
      adapter_dispatch,
    ).into_outcome.as(Crig::ErrorReport)

    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a retrieve handler cannot serve a `other` effect")
  end
end
