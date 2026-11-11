require "../../../wire/decoder"
require "../../../operation/transcription"
require "../../../transcription"
require "../../internal/wire"
require "../completion"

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
          GenerateContentResponse,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::Transcription,
            Crig::Wire::Infallible,
            Crig::TranscriptionResponse,
            Crig::Operation::Transcription::Fold,
          ),
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(GenerateContentResponse)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              frame.as_str,
              ["candidates", "promptFeedback", "usageMetadata"],
            ) do |json|
              GenerateContentResponse.from_json(json)
            end
          end

          def decode(
            event : GenerateContentResponse,
            writer : Crig::Wire::Out(
              Crig::Operation::Transcription,
              Crig::Wire::Infallible,
              Crig::TranscriptionResponse,
              Crig::Operation::Transcription::Fold,
            ),
          ) : Crig::Wire::Flow
            writer.end(normalize(event))
          end

          # Upstream builds the response from typed fields only: no document is
          # kept, and both identities are the ones the reply states.
          private def normalize(response : GenerateContentResponse) : Crig::TranscriptionResponse
            candidate = response.candidates.first? ||
                        raise Crig::ProviderError.response("No response candidates in response")

            parts = [] of String
            if content = candidate.content
              content.parts.each do |part|
                next if part.thought == true

                if text = part.part.text
                  parts << text
                end
              end
            end
            if parts.empty?
              raise Crig::ProviderError.response("Response content contains no text")
            end

            Crig::TranscriptionResponse.new(
              parts.join,
              usage: response.usage_metadata.try(&.token_usage) || Crig::Completion::Usage.new,
              model: response.model_version,
              response_id: response.response_id.empty? ? nil : response.response_id,
            )
          end
        end
      end
    end
  end
end
