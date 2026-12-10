require "./evaluation_result"

module Crig
  module Decision
    # A source of typed decisions (upstream `rig-typesafeai`'s `Evaluate`,
    # #2550): one call answers a query about a shared state, and the answers
    # keep the distribution the source reported.
    #
    # This is the interface every decision API in this port answers on. The
    # sources differ in *how* they decide, never in what a caller reads:
    #
    # - `Crig::Providers::Typesafeai::Jev` asks a hosted service and reports
    #   its distributions (`spec/crig/providers/typesafeai`);
    # - `Crig::Decision::EvalSource` turns a `Crig::Eval` metric — a model
    #   judge, a scored rubric, an embedding distance — into a source;
    # - a deterministic policy answers the same questions without a provider
    #   (`Crig::Agent::Routing`, the model chooser);
    # - downstream code supplies its own by including this module.
    #
    # Crystal has no traits, so this is a structural contract rather than a
    # base class: a source responds to
    #
    # ```
    # def evaluate(state, query : Q) forall Q
    # ```
    #
    # with the query duck-typed and the result an `EvaluationResult` of
    # whatever that query's `decode` produces. A source that cannot answer
    # refuses with the unified `Crig::ProviderError`: a request-classified
    # failure for a malformed state or question set, a response-classified one
    # for an answer it will not accept. Include this marker to declare the
    # intent.
    module Source
    end
  end
end
