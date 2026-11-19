require "../../spec_helper"

# The bus's answer payloads for two families (upstream
# `effect::RetrievedDocuments` and `effect::MemoryOutcome`, #2538). Both are pure
# data: what a retrieval or a memory operation answered, in the shape the
# protocol states.
private alias RetrievedDocuments = Crig::Effect::RetrievedDocuments
private alias MemoryOutcome = Crig::Effect::MemoryOutcome

describe "retrieved documents" do
  # upstream tags the enum `retrieved` with the payload under `results`, and a
  # scored pair is `(score, id, document)` against an id pair of `(score, id)`.
  it "writes scored documents as score, id and document triples" do
    documents = RetrievedDocuments.scored([
      {0.75, "doc-1", JSON.parse(%({"text":"hello"}))},
      {0.5, "doc-2", JSON.parse(%({"text":"bye"}))},
    ])

    documents.to_json.should eq(
      %({"retrieved":"scored","results":[[0.75,"doc-1",{"text":"hello"}],[0.5,"doc-2",{"text":"bye"}]]}),
    )
  end

  it "writes ids as score and id pairs" do
    RetrievedDocuments.ids([{0.75, "doc-1"}, {0.5, "doc-2"}])
      .to_json
      .should eq(%({"retrieved":"ids","results":[[0.75,"doc-1"],[0.5,"doc-2"]]}))
  end

  it "reads both shapes back" do
    ids = RetrievedDocuments.from_json(%({"retrieved":"ids","results":[[0.25,"doc-9"]]}))
    ids.kind.ids?.should be_true
    ids.ids.should eq([{0.25, "doc-9"}])

    scored = RetrievedDocuments.from_json(
      %({"retrieved":"scored","results":[[0.25,"doc-9",{"text":"x"}]]}),
    )
    scored.kind.scored?.should be_true
    scored.scored.not_nil!.first[1].should eq("doc-9")
    scored.scored.not_nil!.first[2]["text"].as_s.should eq("x")
  end
end

describe "a memory outcome" do
  # upstream tags the enum `memory`; only `loaded` carries a payload.
  it "writes each answer under the memory tag" do
    MemoryOutcome.appended.to_json.should eq(%({"memory":"appended"}))
    MemoryOutcome.cleared.to_json.should eq(%({"memory":"cleared"}))
    MemoryOutcome.loaded([Crig::Completion::Message.user("hi")])
      .to_json
      .should start_with(%({"memory":"loaded","messages":[{))
  end

  it "reads a loaded history and an empty answer back" do
    loaded = MemoryOutcome.from_json(%({"memory":"loaded","messages":[]}))
    loaded.kind.loaded?.should be_true
    loaded.messages.should eq([] of Crig::Completion::Message)

    MemoryOutcome.from_json(%({"memory":"cleared"})).kind.cleared?.should be_true
    MemoryOutcome.from_json(%({"memory":"appended"})).kind.appended?.should be_true
  end
end
