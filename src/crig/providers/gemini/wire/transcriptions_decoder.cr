require "../../../wire/decoder"
require "../../../operation/transcription"
require "../../../transcription"
require "../../internal/wire"
require "./media_replies"

module Crig
  module Providers
    module Gemini
      module Wire
        # Decodes a whole `generateContent` reply into a transcript (upstream
        # `TranscriptionsDecoder` and `NormalizeTranscriptionResponse for
        # GenerateContentResponse`): the first candidate's visible text, with
        # Gemini's own usage and the identities the document reports.
        class TranscriptionsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Transcription,
          MediaReply,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::Transcription,
            Crig::Wire::Infallible,
            Crig::TranscriptionResponse,
            Crig::Operation::Transcription::Fold,
          ),
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(MediaReply)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              frame.as_str,
              MediaReplies::MARKERS,
            ) do |json|
              MediaReplies.read(json)
            end
          end

          def decode(
            event : MediaReply,
            writer : Crig::Wire::Out(
              Crig::Operation::Transcription,
              Crig::Wire::Infallible,
              Crig::TranscriptionResponse,
              Crig::Operation::Transcription::Fold,
            ),
          ) : Crig::Wire::Flow
            writer.end(MediaReplies.transcript_of(event))
          end
        end
      end
    end
  end
end
