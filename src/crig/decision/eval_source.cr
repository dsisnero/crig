require "json"
require "../evals"
require "./answer"
require "./evaluation_result"
require "./source"

module Crig
  module Decision
    # A metric as a decision source (rig-core `evals` read as a decision API).
    #
    # A `Crig::Eval` answers pass/fail for one input — through a model judge,
    # a scored rubric, or an embedding distance — and a decision source answers
    # a typed question with its probability. This adapter is the bridge in one
    # direction: it answers a yes/no question with the metric's verdict, so a
    # metric stands where a source is expected (the other direction is
    # `SourceEval`).
    #
    # The verdict is a fact, not a distribution: yes is 1.0 and no is 0.0, and
    # an invalid verdict (the metric could not judge) is a refused decision
    # rather than a silent pass. The answer object is built in the protocol's
    # own spelling and validated by `query.decode`, so a caller asking anything
    # but a yes/no question is refused by the same rule as anywhere else.
    struct EvalSource(M)
      include Source

      # The model a local source reports, so a result says where it came from.
      MODEL = "eval"

      # The metric whose verdict answers the question.
      getter metric : M

      def initialize(@metric : M)
      end

      def evaluate(state, query : Q) forall Q
        outcome = @metric.eval(state.to_s)
        if reason = outcome.reason
          raise Crig::ProviderError.response(reason)
        end

        probability = outcome.is_pass ? 1.0 : 0.0
        answers = query.decode(JSON.parse(%({"type":"noul","noul":#{probability}})))
        EvaluationResult(typeof(answers)).new(answers, MODEL)
      end
    end
  end
end
