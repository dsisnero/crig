require "json"
require "../../provider_error"

module Crig
  module Providers
    module Typesafeai
      # A choice label's wire spelling (upstream `questions.rs`'s serde
      # round-trip, #2550): the label serializes to a JSON string, and that
      # same string deserializes back to an equal value.
      #
      # Crystal has no derive, so the JSON spelling is the contract: an enum
      # spell the label the way Crystal's `Enum#to_json` does (snake_case,
      # unlike serde's variant name), and any other label type supplies
      # `to_json` and `self.from_json`.
      module Label
        # The label's wire spelling, refusing a value that is not a JSON
        # string (upstream "choice values must serialize to strings").
        def self.text(value) : String
          JSON.parse(value.to_json).as_s? || raise Crig::ProviderError.request(
            "choice values must serialize to strings"
          )
        end

        # Read a wire label back as `type`, refusing a spelling it cannot
        # read (upstream "choice labels must deserialize to their original
        # values").
        def self.decode(type : T.class, text : String) : T forall T
          type.from_json(text.to_json)
        rescue JSON::ParseException
          raise Crig::ProviderError.request(
            "choice labels must deserialize to their original values"
          )
        end
      end
    end
  end
end
