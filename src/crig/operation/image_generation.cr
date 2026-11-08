require "../wire/operation"
require "../wire/call"
require "../image_generation"
require "../telemetry/span_builder"
require "./stamped"
require "./traced"

module Crig
  module Operation
    # Generating an image (upstream `operation::ImageGeneration`, #2390/#2538):
    # the request names the prompt and its dimensions, the provider answers
    # with the decoded image, and the fold stamps the driver's facts on it
    # under the canonical image-generation span.
    class ImageGeneration < Crig::Wire::Operation
      alias Request = Crig::ImageGenerationRequest
      alias Event = Crig::Wire::Infallible
      alias End = Crig::ImageGenerationResponse
      alias Response = Crig::ImageGenerationResponse
      alias Fold = Crig::Operation::Traced(ImageGeneration, Stamped(ImageGeneration))

      # The stamping fold, recording the response on the call's canonical
      # image-generation span.
      def fold(_request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) ||
                    Crig::Telemetry::GenAiOperation::ImageGeneration
        span = Crig::Telemetry::SpanBuilder.new(
          call.wire.name,
          call.wire.model || "",
          telemetry,
        ).build
        call.instrument(span)
        Fold.new(Stamped(ImageGeneration).new, span)
      end
    end
  end
end
