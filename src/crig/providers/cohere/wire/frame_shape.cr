require "json"

module Crig
  module Providers
    module Cohere
      module Wire
        # Which of Cohere's two chat APIs sent a frame, read off its top-level
        # keys (upstream `providers/cohere/wire.rs::shape`): the native API's
        # events and replies carry a `type` or a `message` object, the
        # Compatibility API's carry OpenAI's `choices`, and the error body is
        # `{"id": …, "message": "…"}`.
        #
        # A reply's reassembler routes by this alone, as upstream's document does,
        # so a frame the port's native decoder does not fold yet is still recorded
        # on the API it belongs to. The decoder's own routing by shape arrives
        # with this family's Compatibility route (`plans/v44.md` Phase 10).
        module FrameShape
          enum Kind
            Native
            Compatibility
            # Cohere's error body.
            Error
          end

          # Which API sent `data`. Frames that are no JSON object are the
          # Compatibility API's, as upstream reads them.
          def self.of(data : String) : Kind
            document =
              begin
                Crig::JSONUtils.parse_full_width(data)
              rescue JSON::ParseException
                return Kind::Compatibility
              end
            frame = document.as_h? || return Kind::Compatibility
            return Kind::Native if frame["type"]?.try(&.as_s?)
            return Kind::Compatibility if frame.has_key?("choices")

            message = frame["message"]?
            return Kind::Compatibility unless message
            return Kind::Native if message.as_h?
            return Kind::Error if message.as_s?

            Kind::Compatibility
          end
        end
      end
    end
  end
end
