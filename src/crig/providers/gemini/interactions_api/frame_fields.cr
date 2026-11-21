require "json"

module Crig
  module Providers
    module Gemini
      module Interactions
        # Reading a frame's required fields (upstream `serde`'s derives, whose
        # missing field is an error). A recognized frame that fails its typed
        # decode is *corrupt*, never skippable, so a missing or mistyped field
        # is stated as a parse failure — the failure the shared classifier reads
        # — not as a provider error that would escape it.
        module InteractionFrameFields
          # A required string field.
          def self.required_string(object : Hash(String, JSON::Any), key : String) : String
            object[key]?.try(&.as_s?) ||
              raise JSON::ParseException.new("interaction frame requires a string `#{key}`", 0, 0)
          end

          # A required nested payload the typed decode reads.
          def self.required_payload(object : Hash(String, JSON::Any), key : String) : JSON::Any
            object[key]? ||
              raise JSON::ParseException.new("interaction frame requires `#{key}`", 0, 0)
          end

          # A required integer field, as the wire's `u32`.
          def self.required_index(object : Hash(String, JSON::Any), key : String) : Int32
            value = object[key]?.try(&.as_i?)
            return value.to_i32 if value

            raise JSON::ParseException.new("interaction frame requires an integer `#{key}`", 0, 0)
          end
        end
      end
    end
  end
end
