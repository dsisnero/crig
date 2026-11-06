require "json"
require "./answer"
require "./question"

module Crig
  module Providers
    module Typesafeai
      # Answer validation (upstream `rig-typesafeai/src/questions.rs`'s
      # `validate`/`distribution`, #2550): an answer is accepted only when it is
      # the kind the question asked for, its labels and rubric match, and its
      # distribution is a probability distribution within the rounding Jev's
      # recordings require.
      module Validation
        # The tolerance an exactly-one distribution may deviate by, when it is
        # not stated in hundredths.
        EXACT_TOLERANCE = 1e-3

        # The largest relaxation a hundredths-rounded distribution may claim, so
        # a large choice set cannot make an unnormalized matrix valid.
        ROUNDING_TOLERANCE_CAP = 0.02

        # The per-entry rounding error a hundredths-rounded value carries.
        HALF_CENT = 0.005

        # Refuse an answer that does not answer `question`.
        def self.validate(question : Question, answer : Answer) : Nil
          case {question.kind, answer.kind}
          when {Question::Kind::Choice, Answer::Kind::Choice}
            validate_choice(question, answer)
          when {Question::Kind::Score, Answer::Kind::Score}
            validate_score(question, answer)
          when {Question::Kind::Noul, Answer::Kind::Noul}
            probability(answer.noul)
          else
            raise Crig::ProviderError.response("answer kind differs from question kind")
          end
        end

        # A choice answer: the label set is the question's, the selected label is
        # its maximum, and the distribution sums to one.
        private def self.validate_choice(question : Question, answer : Answer) : Nil
          criteria = question.criteria.try(&.as_h?) || raise Crig::ProviderError.request(
            "a choice question requires criteria"
          )
          choice = answer.choice || raise Crig::ProviderError.response(
            "choice answer carries no choice"
          )
          unless criteria.has_key?(choice) && criteria.keys.sort! == answer.probabilities.keys.sort!
            raise Crig::ProviderError.response(
              "choice labels differ from the requested alternatives"
            )
          end
          distribution(answer.probabilities)
          probability(answer.confidence)
          selected = answer.probabilities[choice]? || raise Crig::ProviderError.response(
            "selected choice has no probability"
          )
          if answer.probabilities.values.any? { |value| value > selected + 1e-6 }
            raise Crig::ProviderError.response("selected choice is not a maximum")
          end
        end

        # A score answer: the legend is the question's zero-based rubric, the
        # distribution sums to one, the score is inside the rubric, and the score
        # is the distribution's weighted mean within rounding.
        private def self.validate_score(question : Question, answer : Answer) : Nil
          criteria = question.criteria.try(&.as_a?) || raise Crig::ProviderError.request(
            "a score question requires criteria"
          )
          expected = {} of String => JSON::Any
          criteria.each_with_index { |description, index| expected[index.to_s] = description }
          unless expected.keys.sort! == answer.legend.keys.sort! &&
                 expected.keys.sort! == answer.probabilities.keys.sort!
            raise Crig::ProviderError.response(
              "score levels differ from the requested rubric"
            )
          end
          # The legend the provider echoed must restate the rubric's own
          # descriptions, not merely its indices.
          unless expected.all? { |key, description| answer.legend[key] == description }
            raise Crig::ProviderError.response(
              "score levels differ from the requested rubric"
            )
          end
          distribution(answer.probabilities)
          probability(answer.confidence)

          score = answer.score || raise Crig::ProviderError.response("score answer carries no score")
          unless score.finite? && score >= 0.0 && score <= (criteria.size - 1).to_f64
            raise Crig::ProviderError.response("score is outside the rubric")
          end

          total = answer.probabilities.values.sum
          mean = answer.probabilities.keys.sort!.each_with_index.sum do |key, index|
            index.to_f64 * answer.probabilities[key]
          end / total

          # Independently rounded weights move the normalized mean by
          # `sum(|index - mean| * 0.005)`, and the score itself is rounded to
          # hundredths in recorded responses.
          weight_error = if rounded_to_hundredths?(answer.probabilities)
                           answer.probabilities.keys.sort!.each_with_index.sum do |_key, index|
                             (index.to_f64 - mean).abs * HALF_CENT
                           end
                         else
                           0.0
                         end
          return if (score - mean).abs <= weight_error + HALF_CENT + 1e-12

          raise Crig::ProviderError.response(
            "score differs from the probability-weighted mean"
          )
        end

        # Refuse a matrix that is not a probability distribution: every entry in
        # [0, 1], and the sum within the rounding tolerance Jev's recordings
        # need.
        def self.distribution(probabilities : Hash(String, Float64)) : Nil
          probabilities.each_value { |weight| probability(weight) }

          tolerance = if rounded_to_hundredths?(probabilities)
                        (probabilities.size.to_f64 * HALF_CENT).clamp(0.0, ROUNDING_TOLERANCE_CAP) + 1e-12
                      else
                        EXACT_TOLERANCE
                      end
          return if (probabilities.values.sum - 1.0).abs <= tolerance

          raise Crig::ProviderError.response("probabilities do not sum to one")
        end

        # One probability or confidence: finite and inside [0, 1].
        def self.probability(value : Float64?) : Nil
          return if value.try { |number| number.finite? && number >= 0.0 && number <= 1.0 }

          raise Crig::ProviderError.response("probability or confidence is outside [0, 1]")
        end

        # Whether every entry is stated in hundredths, which is how a recorded
        # reply rounds them.
        def self.rounded_to_hundredths?(probabilities : Hash(String, Float64)) : Bool
          probabilities.each_value.all? do |value|
            cents = value * 100.0
            (cents - cents.round).abs <= 1e-9
          end
        end
      end
    end
  end
end
