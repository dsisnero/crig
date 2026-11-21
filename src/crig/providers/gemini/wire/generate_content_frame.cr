require "json"
require "../completion"

module Crig
  module Providers
    module Gemini
      module Wire
        # What one `generateContent` frame is (upstream
        # `providers/gemini/streaming.rs::GenerateContentDecoder::classify`,
        # #2538): the first reusable half of that decoder.
        #
        # A frame is a **chunk** when it carries any of the four markers upstream
        # names — `candidates`, `usageMetadata`, `promptFeedback`, `error`; a frame
        # that carries only `responseId` is **metadata** about the reply (a stream
        # can restate it alone); any other valid JSON is **unmodeled**, which the
        # consumer sees as an opaque item rather than a decode failure. Broken JSON
        # is **corrupt** — a known-shaped frame that cannot be read must not pass as
        # an unknown one.
        #
        # The decoder class (`GenerateContentDecoder`, still owed) is this plus the
        # part merging and the held finish reason; keeping the classification here
        # means the unary reply and the stream share it.
        module GenerateContentFrame
          enum Kind
            # A chunk of the reply.
            Chunk
            # Metadata about the reply, on its own.
            Metadata
            # Valid JSON this family does not model.
            Unknown
            # Invalid JSON.
            Corrupt
          end

          # The four markers that make a frame a chunk (upstream's list, in its
          # order).
          CHUNK_MARKERS = %w[candidates usageMetadata promptFeedback error]

          # What one decoded part does to the block the decoder has open
          # (upstream's part merging, #2538).
          enum Merge
            # It extends the open block of its own kind.
            Append
            # It starts a block of its own.
            New
            # It says nothing: empty text, unsigned.
            Ignore
          end

          # The merge decision for one part, from what the decoder holds: the kind
          # of the open run (nil when none), whether that run already carries a
          # signature, this part's kind, and whether it is empty text or carries a
          # signature.
          #
          # - Empty text with no signature says nothing.
          # - A part of the open run's kind extends it — **unless** that run already
          #   carries a signature, which ends the run.
          # - Anything else starts a block.
          def self.merge(
            open_kind : Symbol?,
            open_signed : Bool,
            part_kind : Symbol,
            empty_text : Bool,
            signed : Bool,
          ) : Merge
            return Merge::Ignore if empty_text && !signed
            return Merge::Append if !open_kind.nil? && open_kind == part_kind && !open_signed

            Merge::New
          end

          # Whether a finish reason **ends** the reply now or is *held*, because a
          # hosted-tool round can send an intermediate finish that a later chunk
          # supersedes (upstream's streaming decoder waits for EOF after a reason).
          # STOP and a token ceiling are held, as is "no reason stated yet";
          # every other reason is a mapped ending and ends the reply at once.
          def self.held?(reason : FinishReason) : Bool
            reason.finish_reason_unspecified? || reason.stop? || reason.max_tokens?
          end

          # What `body` is.
          def self.classify(body : String) : Kind
            value =
              begin
                JSON.parse(body)
              rescue JSON::ParseException
                return Kind::Corrupt
              end

            object = value.as_h?
            return Kind::Unknown unless object

            return Kind::Chunk if CHUNK_MARKERS.any? { |marker| object.has_key?(marker) }
            return Kind::Metadata if object.has_key?("responseId")

            Kind::Unknown
          end
        end
      end
    end
  end
end
