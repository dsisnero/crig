require "../../../spec_helper"

# The typed score question (upstream `rig-typesafeai/src/questions.rs`'s
# `Score<L>`, #2550): array order fixes the zero-based wire positions, the
# variants' own values do not, and the rubric is validated at construction.
private alias JevScore = Crig::Providers::Typesafeai::Score

private enum JevSeverity
  Low  =  5
  High = 20
end

private enum JevProgress
  None
  Partial
  Complete
end

describe Crig::Providers::Typesafeai::Score do
  # upstream `typed_score_uses_supplied_order_and_validates_the_rubric`
  it "uses the supplied order and validates the rubric" do
    question = JevScore(JevSeverity).new(
      JSON.parse(%({"question":"Impact?"})),
      [
        {
          JevSeverity::High,
          JSON.parse(%({"what":"Blocked","not_for":"Workaround available","examples":["Checkout down"]})),
        },
        {JevSeverity::Low, JSON.parse(%("Routine"))},
      ],
    )

    answer = question.decode(JSON.parse(%({
      "type":"score","score":0.75,"confidence":0.5,
      "probabilities":{"0":0.25,"1":0.75},
      "legend":{"0":{"what":"Blocked","not_for":"Workaround available","examples":["Checkout down"]},"1":"Routine"}
    })))

    answer.probabilities[JevSeverity::High].should eq(0.25)
    answer.probabilities[JevSeverity::Low].should eq(0.75)
    answer.score.should eq(0.75)

    expect_raises(Crig::ProviderError) do
      question.decode(JSON.parse(%({
        "type":"score","score":0.75,"confidence":0.5,
        "probabilities":{"0":0.25,"1":0.75},
        "legend":{"0":"Wrong description","1":"Routine"}
      })))
    end

    expect_raises(Crig::ProviderError) do
      JevScore(JevSeverity).new(
        "Impact?",
        [{JevSeverity::High, "High"}, {JevSeverity::High, "Duplicate"}],
      )
    end

    expect_raises(Crig::ProviderError) do
      JevScore(JevSeverity).try_from_iter("Impact?", [{JevSeverity::High, "High"}])
    end

    expect_raises(Crig::ProviderError) do
      JevScore(Int32).try_from_iter("Impact?", (0..10).map { |index| {index, "level"} })
    end
  end

  it "serializes its rubric in the order it was supplied" do
    question = JevScore(JevSeverity).new(
      "Impact?",
      [{JevSeverity::High, "Blocked"}, {JevSeverity::Low, "Routine"}],
    )

    question.questions_json.should eq(
      %({"type":"score","instructions":"Impact?","criteria":["Blocked","Routine"]})
    )
  end

  it "refuses a level the rubric does not carry" do
    question = JevScore(JevSeverity).new(
      "Impact?",
      [{JevSeverity::High, "Blocked"}, {JevSeverity::Low, "Routine"}],
    )

    expect_raises(Crig::ProviderError) do
      question.decode(JSON.parse(%({
        "type":"score","score":2.0,"confidence":1.0,
        "probabilities":{"0":0.0,"1":0.0,"2":1.0},
        "legend":{"0":"Blocked","1":"Routine","2":"Unknown"}
      })))
    end
  end

  # upstream `validates_score_against_distribution`, typed half
  it "validates the score against its distribution" do
    typed = JevScore(Int32).new(
      "Rate",
      [{0, "low"}, {1, "medium"}, {2, "high"}, {3, "highest"}],
    )

    [
      {[0.0, 0.0, 1.0, 0.0], 0.0, false},
      {[0.0, 0.0, 1.0, 0.0], 2.0, true},
      {[0.01, 0.23, 0.67, 0.08], 1.83, true},
      {[0.02, 0.23, 0.67, 0.09], 1.82 / 1.01, true},
      {[0.0, 0.0, 0.0, 0.99], 3.0, true},
      {[0.0, 0.0, 0.0, 1.0], 2.9, false},
      {[0.0, 0.14, 0.76, 0.1], 1.95, true},
      {[0.01, 0.23, 0.67, 0.08], 2.0, false},
      {[0.1234, 0.2345, 0.3456, 0.2965], 1.82, true},
      {[0.1234, 0.2345, 0.3456, 0.2965], 1.84, false},
    ].each do |(weights, score, valid)|
      answer = JSON.parse(%({
        "type":"score","score":#{score},"confidence":0.5,
        "probabilities":{"0":#{weights[0]},"1":#{weights[1]},"2":#{weights[2]},"3":#{weights[3]}},
        "legend":{"0":"low","1":"medium","2":"high","3":"highest"}
      }))

      if valid
        typed.decode(answer)
      else
        expect_raises(Crig::ProviderError) { typed.decode(answer) }
      end
    end
  end

  it "refuses an indeterminate label type that cannot be read back" do
    question = JevScore(JevProgress).new(
      "Progress?",
      [{JevProgress::None, "none"}, {JevProgress::Partial, "partial"}],
    )

    answer = question.decode(JSON.parse(%({
      "type":"score","score":1.0,"confidence":1.0,
      "probabilities":{"0":0.0,"1":1.0},
      "legend":{"0":"none","1":"partial"}
    })))
    answer.probabilities[JevProgress::Partial].should eq(1.0)
  end
end
