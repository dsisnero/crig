require "../../spec_helper"

# The family request payloads a dispatch states (upstream `effect::EmbedInputs`,
# `effect::RerankRequest` and `effect::MemoryOp`, #2538). Each is the wire form a
# handler is asked with, so a read-back has to restore exactly what was sent.
private alias EmbedInputs = Crig::Effect::EmbedInputs
private alias RerankRequest = Crig::Effect::RerankRequest
private alias MemoryOp = Crig::Effect::MemoryOp

describe "an embedding request's inputs" do
  it "writes text documents under their modality" do
    EmbedInputs.texts(["a", "b"]).to_json.should eq(
      %({"modality":"texts","inputs":["a","b"]}),
    )
  end

  it "writes image bytes under their modality" do
    EmbedInputs.images([Bytes[1, 2], Bytes[3]]).to_json.should eq(
      %({"modality":"images","inputs":[[1,2],[3]]}),
    )
  end

  it "reads each modality back" do
    texts = EmbedInputs.from_json(%({"modality":"texts","inputs":["a","b"]}))
    texts.texts?.should be_true
    texts.documents.should eq(["a", "b"])

    images = EmbedInputs.from_json(%({"modality":"images","inputs":[[1,2],[3]]}))
    images.images?.should be_true
    images.bytes.should eq([Bytes[1, 2], Bytes[3]])
  end

  it "refuses a modality it does not know, and one without inputs" do
    expect_raises(Exception) do
      EmbedInputs.from_json(%({"modality":"video","inputs":[]}))
    end

    expect_raises(Exception) do
      EmbedInputs.from_json(%({"modality":"texts"}))
    end
  end
end

describe "a rerank request" do
  it "writes its query and documents, in input order" do
    RerankRequest.new("what is a cat?", ["a cat is", "a dog is"]).to_json.should eq(
      %({"query":"what is a cat?","documents":["a cat is","a dog is"]}),
    )
  end

  it "reads back every field" do
    request = RerankRequest.from_json(%({"query":"q","documents":["a","b"]}))

    request.query.should eq("q")
    request.documents.should eq(["a", "b"])
    request.to_json.should eq(%({"query":"q","documents":["a","b"]}))
  end

  it "refuses a request without its documents" do
    expect_raises(Exception) do
      RerankRequest.from_json(%({"query":"q"}))
    end
  end
end

describe "a memory operation" do
  it "writes each operation under its own tag" do
    operation = MemoryOp.load(Crig::ConversationId.from("c1"))
    operation.to_json.should eq(%({"op":"load","conversation":"c1"}))

    MemoryOp.clear(Crig::ConversationId.from("c1")).to_json.should eq(
      %({"op":"clear","conversation":"c1"}),
    )

    append = MemoryOp.append(Crig::ConversationId.from("c1"), [Crig::Completion::Message.user("hi")])
    append.to_json.should eq(
      %({"op":"append","conversation":"c1","messages":[{"role":"user","content":[{"type":"text","text":"hi"}]}]}),
    )
  end

  it "reads each operation back" do
    load = MemoryOp.from_json(%({"op":"load","conversation":"c1"}))
    load.load?.should be_true
    load.conversation.should eq(Crig::ConversationId.from("c1"))
    load.messages.should be_nil

    append = MemoryOp.from_json(
      %({"op":"append","conversation":"c1","messages":[{"role":"user","content":[{"type":"text","text":"hi"}]}]}),
    )
    append.append?.should be_true
    append.messages.try(&.size).should eq(1)
    append.to_json.should eq(
      %({"op":"append","conversation":"c1","messages":[{"role":"user","content":[{"type":"text","text":"hi"}]}]}),
    )

    MemoryOp.from_json(%({"op":"clear","conversation":"c1"})).clear?.should be_true
  end

  it "refuses an operation it does not know, and an append without its messages" do
    expect_raises(Exception) do
      MemoryOp.from_json(%({"op":"replay","conversation":"c1"}))
    end

    expect_raises(Exception) do
      MemoryOp.from_json(%({"op":"append","conversation":"c1"}))
    end
  end
end
