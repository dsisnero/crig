require "json"

module Crig
  module Providers
    module Typesafeai
      # An answer as the HTTP API spells it (upstream `types.rs::Answer`): a
      # choice, a score, or a noul.
      #
      # The three shapes share one value so a reply can be read without knowing
      # the question kinds, which is how validation learns that an answer's kind
      # differs from the question that asked for it.
      struct Answer
        enum Kind
          Choice
          Score
          Noul
        end

        getter kind : Kind
        # A choice answer's selected label.
        getter choice : String?
        # A score answer's value.
        getter score : Float64?
        # A noul answer's probability.
        getter noul : Float64?
        # The reported distribution, keyed as the question keyed it.
        getter probabilities : Hash(String, Float64)
        # A score answer's legend: the index-to-description map the provider
        # echoed back.
        getter legend : Hash(String, JSON::Any)
        # The answer's own confidence, when the shape carries one.
        getter confidence : Float64?

        def initialize(
          @kind : Kind,
          @probabilities : Hash(String, Float64) = {} of String => Float64,
          @legend : Hash(String, JSON::Any) = {} of String => JSON::Any,
          @choice : String? = nil,
          @score : Float64? = nil,
          @noul : Float64? = nil,
          @confidence : Float64? = nil,
        )
        end

        def self.from_json_value(value : JSON::Any) : self
          object = value.as_h? || raise Crig::ProviderError.response(
            "an answer must be an object"
          )
          tag = object["type"]?.try(&.as_s?) || raise Crig::ProviderError.response(
            "an answer must name a type"
          )
          case tag
          when "choice"
            new(
              Kind::Choice,
              probabilities: parse_probabilities(object["probabilities"]?),
              choice: object["choice"]?.try(&.as_s?),
              confidence: object["confidence"]?.try(&.as_f?),
            )
          when "score"
            new(
              Kind::Score,
              probabilities: parse_probabilities(object["probabilities"]?),
              legend: parse_legend(object["legend"]?),
              score: object["score"]?.try(&.as_f?),
              confidence: object["confidence"]?.try(&.as_f?),
            )
          when "noul"
            new(Kind::Noul, noul: object["noul"]?.try(&.as_f?))
          else
            raise Crig::ProviderError.response("unknown answer type `#{tag}`")
          end
        end

        private def self.parse_probabilities(value : JSON::Any?) : Hash(String, Float64)
          entries = value.try(&.as_h?) || return {} of String => Float64
          entries.transform_values(&.as_f)
        end

        private def self.parse_legend(value : JSON::Any?) : Hash(String, JSON::Any)
          entries = value.try(&.as_h?) || return {} of String => JSON::Any
          entries
        end

        # This answer as the wire spells it (upstream's serde representation).
        def to_json(json : JSON::Builder) : Nil
          json.object do
            case @kind
            when .choice?
              json.field "type", "choice"
              json.field "choice" { json.raw(@choice.to_json) }
              json.field "probabilities" { probabilities_json(json) }
              json.field "confidence" { json.raw(@confidence.to_json) }
            when .score?
              json.field "type", "score"
              json.field "score" { json.raw(@score.to_json) }
              json.field "probabilities" { probabilities_json(json) }
              json.field "legend" do
                json.object do
                  @legend.each do |index, description|
                    json.field(index) { json.raw(description.to_json) }
                  end
                end
              end
              json.field "confidence" { json.raw(@confidence.to_json) }
            when .noul?
              json.field "type", "noul"
              json.field "noul" { json.raw(@noul.to_json) }
            end
          end
        end

        private def probabilities_json(json : JSON::Builder) : Nil
          json.object do
            @probabilities.each do |label, value|
              json.field label, value
            end
          end
        end
      end
    end
  end
end
