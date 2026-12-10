require "../../spec_helper"

# The decision contract's two bridges to rig-core's `evals` (upstream
# `rig-typesafeai`'s typed questions plus `evals`' metrics, #2550): a metric
# answers a yes/no decision question, and a decision source answers a metric.
# Thresholds stay the application's policy, so they are the caller's argument.
private enum Ticket
  Ship
  Hold
end

private alias DecisionAnswer = Crig::Decision::NoulAnswer
private alias DecisionSource = Crig::Decision::Source

# A metric whose verdict the cell states: the shape `LlmJudge` and
# `SemanticSimilarity` report, without a model.
private struct DecisionFixedMetric
  include Crig::Eval(DecisionAnswer)

  def initialize(@passes : Bool, @reason : String? = nil)
  end

  def eval(input : String) : Crig::EvalOutcome(DecisionAnswer)
    return Crig::EvalOutcome(DecisionAnswer).invalid(@reason.not_nil!) if reason = @reason

    answer = DecisionAnswer.new(@passes ? 1.0 : 0.0)
    @passes ? Crig::EvalOutcome(DecisionAnswer).pass(answer) : Crig::EvalOutcome(DecisionAnswer).fail(answer)
  end
end

# A source whose answer the cell states: the shape a remote or local decision
# API reports, without a transport.
private struct DecisionFixedSource
  include DecisionSource

  def initialize(@noul : Float64)
  end

  def evaluate(state, query : Q) forall Q
    answers = query.decode(JSON.parse(%({"type":"noul","noul":#{@noul}})))
    Crig::Decision::EvaluationResult(typeof(answers)).new(answers, "fixed")
  end
end

# A source that refuses, as a malformed state or an answer it will not accept
# does.
private struct DecisionRefusingSource
  include DecisionSource

  def evaluate(state, query : Q) forall Q
    raise Crig::ProviderError.response("the answer is not a decision")
  end
end

# The contract itself in a parameter: a metric adapted to it and a source
# adapted from it are the same thing to a caller.
private def decision_probability(source : DecisionSource, state, question : Crig::Decision::Noul) : Float64
  source.evaluate(state, question).answers.as(DecisionAnswer).noul
end

describe Crig::Decision::EvalSource do
  it "answers a yes/no question with the metric's verdict" do
    source = Crig::Decision::EvalSource.new(DecisionFixedMetric.new(true))

    result = source.evaluate("is this ready?", Crig::Decision::Noul.new("Is this ready?"))

    result.answers.noul.should eq(1.0)
    result.model.should eq(Crig::Decision::EvalSource::MODEL)
    decision_probability(source, "is this ready?", Crig::Decision::Noul.new("Is this ready?")).should eq(1.0)
  end

  it "reports a fail as no, not as a refusal" do
    source = Crig::Decision::EvalSource.new(DecisionFixedMetric.new(false))

    source.evaluate("state", Crig::Decision::Noul.new("Ready?")).answers.noul.should eq(0.0)
  end

  it "refuses a decision it could not judge" do
    source = Crig::Decision::EvalSource.new(DecisionFixedMetric.new(true, reason: "judge unavailable"))

    error = expect_raises(Crig::ProviderError) do
      source.evaluate("state", Crig::Decision::Noul.new("Ready?"))
    end

    error.kind.response?.should be_true
    error.message.to_s.should contain("judge unavailable")
  end

  it "refuses a question whose kind a verdict cannot answer" do
    source = Crig::Decision::EvalSource.new(DecisionFixedMetric.new(true))

    error = expect_raises(Crig::ProviderError) do
      source.evaluate("state", Crig::Decision::Choice(Ticket).new("Pick one", [{Ticket::Ship, "ship it"}, {Ticket::Hold, "hold it"}]))
    end

    error.kind.response?.should be_true
    error.message.to_s.should contain("answer kind differs from question kind")
  end
end

describe Crig::Decision::SourceEval do
  it "passes when the source's probability of yes clears the threshold" do
    metric = Crig::Decision::SourceEval.new(
      DecisionFixedSource.new(0.8),
      Crig::Decision::Noul.new("Is this ready?"),
    )

    outcome = metric.eval("state")

    outcome.is_pass.should be_true
    outcome.score.should_not be_nil
    outcome.score.as(DecisionAnswer).noul.should eq(0.8)
  end

  it "fails below the threshold and honors a stated one" do
    question = Crig::Decision::Noul.new("Is this ready?")

    Crig::Decision::SourceEval.new(DecisionFixedSource.new(0.4), question).eval("state").is_pass.should be_false
    Crig::Decision::SourceEval.new(DecisionFixedSource.new(0.4), question, 0.3).eval("state").is_pass.should be_true
  end

  it "reports a refused decision as invalid" do
    metric = Crig::Decision::SourceEval.new(
      DecisionRefusingSource.new,
      Crig::Decision::Noul.new("Is this ready?"),
    )

    outcome = metric.eval("state")

    outcome.kind.invalid?.should be_true
    outcome.reason.to_s.should contain("the answer is not a decision")
  end

  it "is a metric the eval protocol can batch" do
    metric = Crig::Decision::SourceEval.new(
      DecisionFixedSource.new(0.9),
      Crig::Decision::Noul.new("Is this ready?"),
    )

    outcomes = metric.eval_batch(["one", "two"], 2)

    outcomes.size.should eq(2)
    outcomes.each(&.is_pass.should be_true)
  end
end
