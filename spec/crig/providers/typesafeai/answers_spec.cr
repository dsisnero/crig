require "../../../spec_helper"

# Typesafe's answer protocol and its validation (upstream
# `rig-typesafeai/src/{types,questions}.rs`, #2550): an answer is one of three
# shapes — a choice, a score, or a noul — and it is only accepted when it
# matches the question that asked for it. Reported probabilities are preserved
# as sent, with the bounded hundredth-rounding tolerance Jev's recordings
# require, and never rescaled.
private alias JevQuestion = Crig::Providers::Typesafeai::Question
private alias JevAnswer = Crig::Providers::Typesafeai::Answer
private alias JevValidation = Crig::Providers::Typesafeai::Validation

private def jev_choice_question : JevQuestion
  JevQuestion.from_json_value(JSON.parse(%({"type":"choice","instructions":"Which team?","criteria":{"billing":"Charges","technical":"Faults","other":"Anything else"}})))
end

private def jev_score_question : JevQuestion
  JevQuestion.from_json_value(JSON.parse(%({"type":"score","instructions":"How soon?","criteria":["No deadline","Within a week","Today"]})))
end

private def jev_noul_question : JevQuestion
  JevQuestion.from_json_value(JSON.parse(%({"type":"noul","instructions":"Was a refund requested?"})))
end

private def jev_answer(json : String) : JevAnswer
  JevAnswer.from_json_value(JSON.parse(json))
end

private def jev_probabilities(pairs : Hash(String, Float64)) : Hash(String, Float64)
  pairs
end

describe Crig::Providers::Typesafeai::Answer do
  it "decodes each of the three answer shapes" do
    choice = jev_answer(%({"type":"choice","choice":"billing","confidence":1.0,"probabilities":{"billing":1.0,"technical":0.0,"other":0.0}}))
    choice.kind.choice?.should be_true
    choice.choice.should eq("billing")
    choice.confidence.should eq(1.0)
    choice.probabilities["billing"].should eq(1.0)

    score = jev_answer(%({"type":"score","score":2.0,"confidence":1.0,"legend":{"0":"No deadline","1":"Within a week","2":"Today"},"probabilities":{"0":0.0,"1":0.0,"2":1.0}}))
    score.kind.score?.should be_true
    score.score.should eq(2.0)
    score.legend["2"].as_s.should eq("Today")

    noul = jev_answer(%({"type":"noul","noul":0.99}))
    noul.kind.noul?.should be_true
    noul.noul.should eq(0.99)
  end

  it "refuses a tag it does not model" do
    error = expect_raises(Crig::ProviderError) do
      jev_answer(%({"type":"ranked","value":1}))
    end
    error.message.to_s.should contain("ranked")
  end
end

describe "Typesafe's answer validation (upstream #2550)" do
  # upstream `rejects_corrupt_answers`
  it "refuses a corrupt answer" do
    question = jev_choice_question

    [
      # An answer of another kind than the question asked for.
      %({"type":"noul","noul":0.5}),
      # A label the question never offered.
      %({"type":"choice","choice":"unknown","confidence":1.0,"probabilities":{"unknown":1.0}}),
      # Probabilities that do not sum to one.
      %({"type":"choice","choice":"billing","confidence":1.0,"probabilities":{"billing":0.5,"technical":0.0,"other":0.0}}),
      # A confidence outside [0, 1].
      %({"type":"choice","choice":"billing","confidence":1.2,"probabilities":{"billing":1.0,"technical":0.0,"other":0.0}}),
    ].each do |replacement|
      error = expect_raises(Crig::ProviderError) do
        JevValidation.validate(question, jev_answer(replacement))
      end
      error.message.to_s.should_not be_empty
    end
  end

  it "accepts the recorded answers for their questions" do
    JevValidation.validate(
      jev_choice_question,
      jev_answer(%({"type":"choice","choice":"billing","confidence":1.0,"probabilities":{"billing":1.0,"technical":0.0,"other":0.0}})),
    )

    JevValidation.validate(
      jev_score_question,
      jev_answer(%({"type":"score","score":2.0,"confidence":1.0,"legend":{"0":"No deadline","1":"Within a week","2":"Today"},"probabilities":{"0":0.0,"1":0.0,"2":1.0}})),
    )

    JevValidation.validate(jev_noul_question, jev_answer(%({"type":"noul","noul":0.99})))
  end

  it "refuses a score whose legend differs from the requested rubric" do
    error = expect_raises(Crig::ProviderError) do
      JevValidation.validate(
        jev_score_question,
        jev_answer(%({"type":"score","score":1.0,"confidence":1.0,"legend":{"0":"Other","1":"Within a week","2":"Today"},"probabilities":{"0":0.0,"1":1.0,"2":0.0}})),
      )
    end
    error.message.to_s.should contain("rubric")
  end

  it "refuses a score that is not the probability-weighted mean" do
    error = expect_raises(Crig::ProviderError) do
      JevValidation.validate(
        jev_score_question,
        jev_answer(%({"type":"score","score":0.0,"confidence":1.0,"legend":{"0":"No deadline","1":"Within a week","2":"Today"},"probabilities":{"0":0.0,"1":0.0,"2":1.0}})),
      )
    end
    error.message.to_s.should contain("weighted mean")
  end

  # upstream `bounds_probability_rounding_tolerance`
  it "bounds the rounding tolerance of a probability distribution" do
    [
      {"0" => 0.01, "1" => 0.23, "2" => 0.67, "3" => 0.08},
      {"0" => 0.02, "1" => 0.23, "2" => 0.67, "3" => 0.09},
      {"0" => 0.24, "1" => 0.24, "2" => 0.25, "3" => 0.25},
      {"0" => 0.25, "1" => 0.25, "2" => 0.26, "3" => 0.26},
    ].each do |weights|
      JevValidation.distribution(jev_probabilities(weights))
    end

    [
      {"0" => 0.5, "1" => 0.0, "2" => 0.0},
      {"0" => 0.24, "1" => 0.24, "2" => 0.24, "3" => 0.25},
      {"0" => 0.241, "1" => 0.239, "2" => 0.25, "3" => 0.26},
      {"0" => -0.01, "1" => 1.01},
      {"0" => Float64::NAN, "1" => 1.0},
      {"0" => Float64::INFINITY, "1" => 0.0},
    ].each do |weights|
      expect_raises(Crig::ProviderError) do
        JevValidation.distribution(jev_probabilities(weights))
      end
    end
  end
end
