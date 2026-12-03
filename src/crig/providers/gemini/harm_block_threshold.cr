require "base64"

module Crig::Providers::Gemini
  enum HarmBlockThreshold
    HarmBlockThresholdUnspecified
    BlockLowAndAbove
    BlockMediumAndAbove
    BlockOnlyHigh
    BlockNone
    Off

    def self.parse(value : String) : self
      case value
      when "HARM_BLOCK_THRESHOLD_UNSPECIFIED" then HarmBlockThresholdUnspecified
      when "BLOCK_LOW_AND_ABOVE"              then BlockLowAndAbove
      when "BLOCK_MEDIUM_AND_ABOVE"           then BlockMediumAndAbove
      when "BLOCK_ONLY_HIGH"                  then BlockOnlyHigh
      when "BLOCK_NONE"                       then BlockNone
      when "OFF"                              then Off
      else
        raise Crig::ProviderError.response("Unknown Gemini harm block threshold: #{value}")
      end
    end

    def self.new(pull : JSON::PullParser)
      parse(pull.read_string)
    end

    # The GenerateContent spelling, such as `BLOCK_ONLY_HIGH`.
    def to_wire : String
      case self
      in .harm_block_threshold_unspecified? then "HARM_BLOCK_THRESHOLD_UNSPECIFIED"
      in .block_low_and_above?              then "BLOCK_LOW_AND_ABOVE"
      in .block_medium_and_above?           then "BLOCK_MEDIUM_AND_ABOVE"
      in .block_only_high?                  then "BLOCK_ONLY_HIGH"
      in .block_none?                       then "BLOCK_NONE"
      in .off?                              then "OFF"
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(to_wire)
    end

    # The Interactions spelling, such as `block_only_high` (upstream's
    # `HarmBlockThreshold::interactions`). The unspecified default has none.
    def to_interactions_wire : String
      case self
      in .block_low_and_above?    then "block_low_and_above"
      in .block_medium_and_above? then "block_medium_and_above"
      in .block_only_high?        then "block_only_high"
      in .block_none?             then "block_none"
      in .off?                    then "off"
      in .harm_block_threshold_unspecified?
        raise Crig::EncodeError.request(
          "a Gemini interactions safety setting needs a threshold; " \
          "`HARM_BLOCK_THRESHOLD_UNSPECIFIED` has no Interactions spelling")
      end
    end
  end
end
