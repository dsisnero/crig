require "json"

module Crig
  module Providers
    module Gemini
      module Wire
        # The two facts a `generateContent` / `streamGenerateContent` frame
        # states about itself (upstream `providers/gemini/streaming.rs`,
        # #2538): which top-level fields make a frame a *chunk* of the reply,
        # and which make it metadata about the reply and nothing more.
        #
        # `GenerateContentDecoder#classify` hands both to
        # `Providers::Internal::Wire.classify_marker_keyed_frame`, so the
        # decode-then-validate policy (a recognized frame must fully decode,
        # else it is corrupt; other valid JSON is unmodeled) stays in one
        # place.
        module GenerateContentFrame
          # Every genuine chunk carries at least one of these: candidates, a
          # usage report, the prompt feedback a blocked prompt answers with
          # (its only chunk may carry nothing else), or the service's in-band
          # abort. Upstream's `RECOGNIZABLE_CHUNK_KEYS`, in its order.
          CHUNK_MARKERS = %w[candidates usageMetadata promptFeedback error]

          # Whether `body` is metadata about the reply rather than a chunk of
          # it: a frame carrying `responseId` and nothing else (upstream's
          # `ResponseIdOnly`, which denies unknown fields). A stream restates
          # the id alone, and that frame must decode — it must not read as
          # unmodeled content, which would truncate the reply.
          def self.analysis_only?(body : String) : Bool
            object = JSON.parse(body).as_h?
            return false unless object

            object.size == 1 && object.has_key?("responseId")
          rescue JSON::ParseException
            false
          end
        end
      end
    end
  end
end
