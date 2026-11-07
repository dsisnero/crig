require "../../../spec_helper"

# The noul question and the protocol's local construction invariants (upstream
# `rig-typesafeai/src/questions.rs`'s `Noul`, `content` and `state`, #2550).
private alias JevNoul = Crig::Providers::Typesafeai::Noul
private alias JevValidation = Crig::Providers::Typesafeai::Validation

describe Crig::Providers::Typesafeai::Noul do
  it "serializes without criteria, then with both outcomes" do
    bare = JevNoul.new("Was a refund requested?")
    bare.questions_json.should eq(
      %({"type":"noul","instructions":"Was a refund requested?"})
    )

    clarified = bare.criteria("Explicit refund", "No explicit refund")
    clarified.questions_json.should eq(
      %({"type":"noul","instructions":"Was a refund requested?","criteria":{"true":"Explicit refund","false":"No explicit refund"}})
    )
  end

  it "reads its probability back" do
    answer = JevNoul.new("Ready?").decode(JSON.parse(%({"type":"noul","noul":0.99})))
    answer.noul.should eq(0.99)
  end

  it "refuses an answer of another kind" do
    expect_raises(Crig::ProviderError) do
      JevNoul.new("Ready?").decode(JSON.parse(
        %({"type":"choice","choice":"yes","confidence":1.0,"probabilities":{"yes":1.0}})
      ))
    end
  end
end

# upstream `validates_description_shapes_and_dynamic_counts`
describe "Typesafe's question construction invariants (upstream #2550)" do
  it "validates description shapes and dynamic counts" do
    expect_raises(Crig::ProviderError) do
      Crig::Providers::Typesafeai::Choice(String).try_from_iter("choose", [] of Tuple(String, String))
    end

    expect_raises(Crig::ProviderError) do
      Crig::Providers::Typesafeai::DynamicScore.try_from_iter("rate", ["level"] * 11)
    end

    expect_raises(Crig::ProviderError) do
      JevNoul.new(42)
    end

    JevNoul.new(nil).criteria(nil, ["no evidence"])

    expect_raises(Crig::ProviderError) do
      JevValidation.state(nil)
    end

    JevValidation.state(JSON.parse(%({"message":"hello"})))
  end

  it "refuses instructions that are neither text, structure, nor null" do
    expect_raises(Crig::ProviderError) do
      JevNoul.new(true)
    end

    expect_raises(Crig::ProviderError) do
      JevValidation.content(3.5)
    end

    JevValidation.content(%("text"))
    JevValidation.content(nil)
  end
end
