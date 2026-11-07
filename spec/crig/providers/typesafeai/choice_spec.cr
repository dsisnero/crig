require "../../../spec_helper"

# The typed choice question (upstream `rig-typesafeai/src/questions.rs`'s
# `Choice<T>`, #2550): alternatives are validated at construction and answers
# are read back as the caller's own label type.
private alias JevChoice = Crig::Providers::Typesafeai::Choice

private enum JevChoiceRoute
  Billing
  Technical
  Other
end

# A label whose two spellings disagree with its two values: it serializes
# "first" for one value but reads that spelling back as the other.
private struct JevAsymmetricLabel
  enum Key
    First
    Second
  end

  getter key : Key

  def initialize(@key : Key)
  end

  def to_json(json : JSON::Builder) : Nil
    json.string(@key.first? ? "first" : "second")
  end

  def self.from_json(_string : String) : self
    new(Key::Second)
  end

  def ==(other : self) : Bool
    @key == other.key
  end
end

# A label that serializes as an object rather than a string.
private struct JevObjectLabel
  def to_json(json : JSON::Builder) : Nil
    json.object { json.field "kind", "one" }
  end

  def self.from_json(_string : String) : self
    new
  end
end

describe Crig::Providers::Typesafeai::Choice do
  it "serializes alternatives keyed by their own wire spelling" do
    question = JevChoice(JevChoiceRoute).new(
      "Which team?",
      [
        {JevChoiceRoute::Billing, "Charges, payments, and refunds"},
        {JevChoiceRoute::Technical, "Software faults"},
        {JevChoiceRoute::Other, nil},
      ],
    )

    question.questions_json.should eq(
      %({"type":"choice","instructions":"Which team?","criteria":{"billing":"Charges, payments, and refunds","technical":"Software faults","other":null}})
    )
  end

  it "accepts structured instructions and descriptions" do
    question = JevChoice(JevChoiceRoute).new(
      JSON.parse(%({"question":"Which team?","focus":"Use the message"})),
      [
        {JevChoiceRoute::Billing, JSON.parse(%({"description":"Charges","examples":["duplicate charge"]}))},
        {JevChoiceRoute::Other, nil},
      ],
    )

    parsed = JSON.parse(question.questions_json)
    parsed["instructions"]["focus"].as_s.should eq("Use the message")
    parsed["criteria"]["billing"]["examples"][0].as_s.should eq("duplicate charge")
    parsed["criteria"]["other"].raw.should be_nil
  end

  it "reads an answer back as the caller's label type" do
    question = JevChoice(JevChoiceRoute).new(
      "Which team?",
      [
        {JevChoiceRoute::Billing, "Charges"},
        {JevChoiceRoute::Technical, "Faults"},
        {JevChoiceRoute::Other, "Anything else"},
      ],
    )

    answer = question.decode(JSON.parse(
      %({"type":"choice","choice":"billing","confidence":1.0,"probabilities":{"billing":1.0,"technical":0.0,"other":0.0}})
    ))

    answer.choice.should eq(JevChoiceRoute::Billing)
    answer.probabilities[JevChoiceRoute::Technical].should eq(0.0)
    answer.confidence.should eq(1.0)
  end

  it "refuses an answer whose label the question never offered" do
    question = JevChoice(JevChoiceRoute).new(
      "Which team?",
      [{JevChoiceRoute::Billing, "Charges"}, {JevChoiceRoute::Other, "Anything else"}],
    )

    expect_raises(Crig::ProviderError) do
      question.decode(JSON.parse(
        %({"type":"choice","choice":"technical","confidence":1.0,"probabilities":{"technical":1.0}})
      ))
    end
  end

  it "refuses a single alternative, an empty label, and a repeated label" do
    expect_raises(Crig::ProviderError) do
      JevChoice(JevChoiceRoute).try_from_iter(
        "Choose",
        [{JevChoiceRoute::Billing, "Only one"}],
      )
    end

    expect_raises(Crig::ProviderError) do
      JevChoice(JevChoiceRoute).new(
        "Choose",
        [{JevChoiceRoute::Billing, "One"}, {JevChoiceRoute::Billing, "Two"}],
      )
    end

    expect_raises(Crig::ProviderError) do
      JevChoice(String).new("Choose", [{"", "One"}, {"other", "Two"}])
    end
  end

  # upstream `rejects_labels_that_decode_to_a_different_variant`
  it "refuses labels that decode to a different value" do
    first = JevAsymmetricLabel.new(JevAsymmetricLabel::Key::First)
    second = JevAsymmetricLabel.new(JevAsymmetricLabel::Key::Second)

    error = expect_raises(Crig::ProviderError) do
      JevChoice(JevAsymmetricLabel).new(
        "choose",
        [{first, "one"}, {second, "two"}],
      )
    end
    error.message.to_s.should contain("round-trip")
  end

  # upstream `rejects_non_string_choice_serialization`
  it "refuses labels that do not serialize as strings" do
    expect_raises(Crig::ProviderError) do
      JevChoice(JevObjectLabel).new(
        "Choose",
        [{JevObjectLabel.new, "One"}, {JevObjectLabel.new, "Two"}],
      )
    end

    expect_raises(Crig::ProviderError) do
      JevChoice(Int32).new("Choose", [{1, "One"}, {2, "Two"}])
    end
  end

  it "names a runtime standalone question" do
    named = JevChoice(JevChoiceRoute)
      .new("Which team?", [{JevChoiceRoute::Billing, "Charges"}, {JevChoiceRoute::Other, "Other"}])
      .named("route")

    named.questions_json.should eq(
      %({"route":{"type":"choice","instructions":"Which team?","criteria":{"billing":"Charges","other":"Other"}}})
    )
    named.decode(JSON.parse(
      %({"route":{"type":"choice","choice":"other","confidence":1.0,"probabilities":{"billing":0.0,"other":1.0}}})
    )).choice.should eq(JevChoiceRoute::Other)
  end
end
