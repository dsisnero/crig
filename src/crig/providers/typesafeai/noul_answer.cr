require "json"
require "../../provider_error"
require "./answer"

module Crig
  module Providers
    module Typesafeai
      # The probability of yes (upstream `NoulAnswer`, #2550). Thresholds
      # belong to the application's policy.
      struct NoulAnswer
        # The probability that the answer is yes.
        getter noul : Float64

        def initialize(@noul : Float64)
        end

        # Read a validated protocol answer into its application shape
        # (upstream `decode.rs`'s `DecodeAnswer`).
        def self.decode(answer : Answer) : self
          unless answer.kind.noul?
            raise Crig::ProviderError.response("answer kind differs from question kind")
          end
          new(answer.noul || raise Crig::ProviderError.response(
            "noul answer carries no probability"
          ))
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "noul", @noul
          end
        end

        def self.from_json(string : String) : self
          new(JSON.parse(string)["noul"].as_f)
        end
      end
    end
  end
end
