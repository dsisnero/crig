require "base64"
require "../../../wire/decoder"
require "../../../operation/image_generation"
require "../../../image_generation"
require "../../internal/wire"
require "./media_replies"

module Crig
  module Providers
    module Gemini
      module Wire
        # Decodes a whole `generateContent` reply into an image (upstream
        # `ImagesDecoder` and `NormalizeImageGenerationResponse for
        # GenerateContentResponse`): the first non-thought `inlineData` part
        # whose MIME type is an image, with Gemini's own usage and the
        # identities the document reports.
        class ImagesDecoder < Crig::Wire::Decoder(
          Crig::Operation::ImageGeneration,
          MediaReply,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::ImageGeneration,
            Crig::Wire::Infallible,
            Crig::ImageGenerationResponse,
            Crig::Operation::ImageGeneration::Fold,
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
              Crig::Operation::ImageGeneration,
              Crig::Wire::Infallible,
              Crig::ImageGenerationResponse,
              Crig::Operation::ImageGeneration::Fold,
            ),
          ) : Crig::Wire::Flow
            writer.end(MediaReplies.image_of(event))
          end
        end
      end
    end
  end
end
