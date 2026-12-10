require "../evals"
require "./noul"
require "./noul_answer"
require "./source"

module Crig
  module Decision
    # A decision source as an eval metric (rig-core `evals` read as a decision
    # API): ask a yes/no question about the input and pass when the source's
    # probability of yes clears the threshold.
    #
    # The protocol keeps thresholds in the application ("thresholds belong to
    # the application's policy"), so the threshold is this adapter's argument
    # rather than something a source decides. A refused decision is an invalid
    # outcome, which is how every other metric reports a judge that could not
    # answer — the input is neither a pass nor a fail.
    struct SourceEval(S)
      include Crig::Eval(NoulAnswer)

      # The source whose probability answers the question.
      getter source : S
      # The question asked of the source for every input.
      getter question : Noul
      # The probability of yes at or above which the input passes.
      getter threshold : Float64

      def initialize(@source : S, @question : Noul, @threshold : Float64 = 0.5)
      end

      def eval(input : String) : Crig::EvalOutcome(NoulAnswer)
        answer = @source.evaluate(input, @question).answers
        if answer.noul >= @threshold
          Crig::EvalOutcome(NoulAnswer).pass(answer)
        else
          Crig::EvalOutcome(NoulAnswer).fail(answer)
        end
      rescue ex : Crig::ProviderError
        Crig::EvalOutcome(NoulAnswer).invalid(ex.message || ex.class.name)
      end
    end
  end
end
