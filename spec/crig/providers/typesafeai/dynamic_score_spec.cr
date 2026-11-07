require "../../../spec_helper"

# The runtime-rubric score question (upstream
# `rig-typesafeai/src/questions.rs`'s `DynamicScore`, #2550): levels run from
# low to high, may be structured, and are validated at construction.
private alias JevDynamicScore = Crig::Providers::Typesafeai::DynamicScore

private alias JevDynamicScoreAnswer = Crig::Providers::Typesafeai::DynamicScoreAnswer

describe Crig::Providers::Typesafeai::DynamicScore do
  it "serializes a structured runtime rubric" do
    question = JevDynamicScore.new(
      "How soon?",
      [
        JSON.parse(%({"deadline":"none"})),
        JSON.parse(%({"deadline":"within a week"})),
        JSON.parse(%({"deadline":"today"})),
      ],
    )

    question.questions_json.should eq(
      %({"type":"score","instructions":"How soon?","criteria":[{"deadline":"none"},{"deadline":"within a week"},{"deadline":"today"}]})
    )
  end

  it "reads an answer back by zero-based position" do
    question = JevDynamicScore.new("How soon?", ["No deadline", "Within a week", "Today"])

    answer = question.decode(JSON.parse(%({
      "type":"score","score":2.0,"confidence":1.0,
      "probabilities":{"0":0.0,"1":0.0,"2":1.0},
      "legend":{"0":"No deadline","1":"Within a week","2":"Today"}
    })))

    answer.score.should eq(2.0)
    answer.probabilities[2].should eq(1.0)
    answer.legend[2].as_s.should eq("Today")
  end

  it "refuses a rubric outside two to ten levels" do
    expect_raises(Crig::ProviderError) do
      JevDynamicScore.try_from_iter("rate", ["only one"])
    end

    expect_raises(Crig::ProviderError) do
      JevDynamicScore.try_from_iter("rate", ["level"] * 11)
    end
  end

  # upstream `validates_score_against_distribution`, dynamic half
  it "validates the score against its distribution" do
    dynamic = JevDynamicScore.new("Rate", ["low", "medium", "high", "highest"])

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
        dynamic.decode(answer)
      else
        expect_raises(Crig::ProviderError) { dynamic.decode(answer) }
      end
    end
  end

  # upstream `recorded_rounded_probability_matrix`'s preserved rounding, at
  # the answer layer: a captured matrix summing to 0.99 keeps its own weights.
  it "keeps a recorded hundredths matrix as sent" do
    answer = JevDynamicScoreAnswer.decode(
      Crig::Providers::Typesafeai::Answer.from_json_value(JSON.parse(%({
        "type":"score","score":1.83,"confidence":0.5,
        "probabilities":{"0":0.01,"1":0.23,"2":0.67,"3":0.08},
        "legend":{"0":"none","1":"partial","2":"most","3":"all"}
      }))),
    )

    answer.probabilities.should eq({0 => 0.01, 1 => 0.23, 2 => 0.67, 3 => 0.08})
    (answer.probabilities.values.sum - 0.99).abs.should be < 1e-12
  end
end
