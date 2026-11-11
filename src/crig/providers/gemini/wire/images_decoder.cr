require "base64"
require "../../../wire/decoder"
require "../../../operation/image_generation"
require "../../../image_generation"
require "../../internal/wire"
require "../completion"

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
          GenerateContentResponse,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::ImageGeneration,
            Crig::Wire::Infallible,
            Crig::ImageGenerationResponse,
            Crig::Operation::ImageGeneration::Fold,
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
              Crig::Operation::ImageGeneration,
              Crig::Wire::Infallible,
              Crig::ImageGenerationResponse,
              Crig::Operation::ImageGeneration::Fold,
            ),
          ) : Crig::Wire::Flow
            writer.end(normalize(event))
          end

          # Upstream builds the response from typed fields only: no document is
          # kept, and both identities are the ones the reply states.
          private def normalize(response : GenerateContentResponse) : Crig::ImageGenerationResponse
            Crig::ImageGenerationResponse.new(
              first_image_bytes(response),
              usage: response.usage_metadata.try(&.token_usage) || Crig::Completion::Usage.new,
              model: response.model_version,
              response_id: response.response_id.empty? ? nil : response.response_id,
            )
          end

          # The first image a candidate carries that is not a thought. A reply
          # with no candidates (a blocked prompt) reports the same error: the
          # document parsed, it simply holds no image.
          private def first_image_bytes(response : GenerateContentResponse) : Bytes
            response.candidates.each do |candidate|
              content = candidate.content
              next unless content

              content.parts.each do |part|
                next if part.thought == true

                if inline = part.part.inline_data
                  next unless inline.mime_type.starts_with?("image/")

                  return decode_base64(inline.data)
                end
              end
            end

            raise Crig::ProviderError.response("Gemini image generation response did not include image data")
          end

          private def decode_base64(data : String) : Bytes
            Base64.decode(data)
          rescue error : Base64::Error
            raise Crig::ProviderError.response("Gemini image data was not valid base64: #{error.message}")
          end
        end
      end
    end
  end
end
