require "json"
require "../../provider_error"
require "./answer"
require "./label"

module Crig
  module Providers
    module Typesafeai
      # A selected alternative and the full distribution over the supplied
      # alternatives (upstream `ChoiceAnswer<T>`, #2550).
      struct ChoiceAnswer(L)
        # The selected application value.
        getter choice : L
        # The distribution over the supplied alternatives, in reported order.
        getter probabilities : Hash(L, Float64)
        # Provider-reported concentration, not a probability of correctness.
        getter confidence : Float64

        def initialize(
          @choice : L,
          @probabilities : Hash(L, Float64),
          @confidence : Float64,
        )
        end

        # Read a validated protocol answer into its application shape
        # (upstream `decode.rs`'s `DecodeAnswer`).
        def self.decode(answer : Answer) : self
          unless answer.kind.choice?
            raise Crig::ProviderError.response("answer kind differs from question kind")
          end
          choice = answer.choice || raise Crig::ProviderError.response(
            "choice answer carries no choice"
          )
          confidence = answer.confidence || raise Crig::ProviderError.response(
            "choice answer carries no confidence"
          )
          probabilities = {} of L => Float64
          answer.probabilities.each do |label, value|
            probabilities[Label.decode(L, label)] = value
          end
          new(Label.decode(L, choice), probabilities, confidence)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "choice", Label.text(@choice)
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
            Label.decode(L, object["choice"].as_s),
            probabilities,
            object["confidence"].as_f,
          )
        end
      end
    end
  end
end
