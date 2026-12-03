require "base64"

module Crig::Providers::Gemini
  struct TopCandidate
    include JSON::Serializable

    getter candidates : Array(LogProbCandidate) = [] of LogProbCandidate

    def initialize(@candidates : Array(LogProbCandidate) = [] of LogProbCandidate)
    end
  end
end
