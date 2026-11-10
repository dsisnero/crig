require "json"

module Crig
  module Providers
    module OpenAI
      module Wire
        # Hyperbolic's speech reply: the audio base64-encoded in a JSON
        # envelope rather than the bytes themselves (upstream `SpeechReply`).
        struct SpeechReply
          getter audio : String

          def initialize(@audio : String)
          end

          def self.from_json_value(value : JSON::Any) : self
            object = value.as_h? || raise JSON::ParseException.new(
              "a speech reply is an object", 0, 0
            )
            encoded = object["audio"]?.try(&.as_s?) || raise JSON::ParseException.new(
              "a speech reply carries no audio", 0, 0
            )
            new(encoded)
          end
        end
      end
    end
  end
end
