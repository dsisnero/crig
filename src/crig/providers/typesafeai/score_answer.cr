require "json"
require "../../provider_error"
require "./answer"
require "./label"

module Crig
  module Providers
    module Typesafeai
      # The expected zero-based rubric position and the distribution over the
      # supplied levels (upstream `ScoreAnswer<L>`, #2550).
      struct ScoreAnswer(L)
        # Probability-weighted mean of zero-based positions in the rubric.
        getter score : Float64
        # The probability for each rubric variant, in reported order.
        getter probabilities : Hash(L, Float64)
        # Provider-reported distribution concentration.
        getter confidence : Float64

        def initialize(
          @score : Float64,
          @probabilities : Hash(L, Float64),
          @confidence : Float64,
        )
        end

        # Read a validated protocol answer into its application shape
        # (upstream `decode.rs`'s `DecodeAnswer`).
        def self.decode(answer : Answer, levels : Array(L)) : self
          unless answer.kind.score?
            raise Crig::ProviderError.response("answer kind differs from question kind")
          end
          score = answer.score || raise Crig::ProviderError.response(
            "score answer carries no score"
          )
          confidence = answer.confidence || raise Crig::ProviderError.response(
            "score answer carries no confidence"
          )
          probabilities = {} of L => Float64
          answer.probabilities.each do |index, value|
            position = index.to_i? || raise Crig::ProviderError.response(
              "invalid score index: #{index}"
            )
            level = levels[position]? || raise Crig::ProviderError.response(
              "unknown score level: #{position}"
            )
            probabilities[level] = value
          end
          new(score, probabilities, confidence)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "score", @score
            json.field "probabilities" do
              json.object do
                @probabilities.each do |label, value|
                  json.field Label.text(label), value
                end
              end
            end
            json.field "confidence", @confidence
          end
        end

        def self.from_json(string : String) : self
          object = JSON.parse(string).as_h
          probabilities = {} of L => Float64
          object["probabilities"].as_h.each do |label, value|
            probabilities[Label.decode(L, label)] = value.as_f
          end
          new(
            object["score"].as_f,
            probabilities,
            object["confidence"].as_f,
          )
        end
      end
    end
  end
end
