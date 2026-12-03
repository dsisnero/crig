require "base64"

module Crig::Providers::Gemini
  struct LogProbCandidate
    include JSON::Serializable

    getter token : String?
    @[JSON::Field(key: "tokenId")]
    getter token_id : Int32?
    @[JSON::Field(key: "logProbability")]
    getter log_probability : Float64?

    def initialize(@token : String? = nil, @token_id : Int32? = nil, @log_probability : Float64? = nil)
    end
  end
end
