require "base64"

module Crig::Providers::Gemini
  struct LogprobsResult
    include JSON::Serializable

    @[JSON::Field(key: "topCandidates")]
    getter top_candidates : Array(TopCandidate) = [] of TopCandidate
    @[JSON::Field(key: "logProbabilitySum")]
    getter log_probability_sum : Float64?
    @[JSON::Field(key: "chosenCandidates")]
    getter chosen_candidates : Array(LogProbCandidate) = [] of LogProbCandidate

    def initialize(
      @top_candidates : Array(TopCandidate) = [] of TopCandidate,
      @log_probability_sum : Float64? = nil,
      @chosen_candidates : Array(LogProbCandidate) = [] of LogProbCandidate,
    )
    end
  end
end
