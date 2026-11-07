require "json"
require "../../provider_error"
require "./answer"

module Crig
  module Providers
    module Typesafeai
      # The expected zero-based rubric position and the distribution that
      # produced it, keyed by position (upstream `DynamicScoreAnswer`, #2550).
      struct DynamicScoreAnswer
        # Probability-weighted mean of zero-based rubric indices.
        getter score : Float64
        # The full distribution over the supplied levels, keyed by position.
        getter probabilities : Hash(Int32, Float64)
        # Level indices mapped to their original descriptions.
        getter legend : Hash(Int32, JSON::Any)
        # Provider-reported distribution concentration.
        getter confidence : Float64

        def initialize(
          @score : Float64,
          @probabilities : Hash(Int32, Float64),
          @legend : Hash(Int32, JSON::Any),
          @confidence : Float64,
        )
        end

        # Read a validated protocol answer into its application shape
        # (upstream `decode.rs`'s `DecodeAnswer`).
        def self.decode(answer : Answer) : self
          unless answer.kind.score?
            raise Crig::ProviderError.response("answer kind differs from question kind")
          end
          score = answer.score || raise Crig::ProviderError.response(
            "score answer carries no score"
          )
          confidence = answer.confidence || raise Crig::ProviderError.response(
            "score answer carries no confidence"
          )
          probabilities = {} of Int32 => Float64
          answer.probabilities.each do |key, value|
            probabilities[position(key)] = value
          end
          legend = {} of Int32 => JSON::Any
          answer.legend.each do |key, description|
            legend[position(key)] = description
          end
          new(score, probabilities, legend, confidence)
        end

        private def self.position(key : String) : Int32
          key.to_i? || raise Crig::ProviderError.response("invalid score index: #{key}")
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "score", @score
            json.field "probabilities" do
              json.object do
                @probabilities.each do |index, value|
                  json.field index.to_s, value
                end
              end
            end
            json.field "legend" do
              json.object do
                @legend.each do |index, description|
                  json.field(index.to_s) { json.raw(description.to_json) }
                end
              end
            end
            json.field "confidence", @confidence
          end
        end

        def self.from_json(string : String) : self
          object = JSON.parse(string).as_h
          probabilities = {} of Int32 => Float64
          object["probabilities"].as_h.each do |key, value|
            probabilities[position(key)] = value.as_f
          end
          legend = {} of Int32 => JSON::Any
          object["legend"].as_h.each do |key, description|
            legend[position(key)] = description
          end
          new(
            object["score"].as_f,
            probabilities,
            legend,
            object["confidence"].as_f,
          )
        end
      end
    end
  end
end
