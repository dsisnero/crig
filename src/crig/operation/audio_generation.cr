require "../wire/operation"
require "../wire/call"
require "../audio_generation"
require "../telemetry/span_builder"
require "./stamped"
require "./traced"

module Crig
  module Operation
    # Generating speech (upstream `operation::AudioGeneration`, #2390/#2538):
    # the request names the text, the voice and the speed, the provider answers
    # with the audio bytes, and the fold stamps the driver's facts on it under
    # the canonical audio-generation span.
    class AudioGeneration < Crig::Wire::Operation
      alias Request = Crig::AudioGenerationRequest
      alias Event = Crig::Wire::Infallible
      alias End = Crig::AudioGenerationResponse
      alias Response = Crig::AudioGenerationResponse
      alias Fold = Crig::Operation::Traced(AudioGeneration, Stamped(AudioGeneration))

      # The stamping fold, recording the response on the call's canonical
      # audio-generation span.
      def fold(_request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) ||
                    Crig::Telemetry::GenAiOperation::AudioGeneration
        span = Crig::Telemetry::SpanBuilder.new(
          call.wire.name,
          call.wire.model || "",
          telemetry,
        ).build
        call.instrument(span)
        Fold.new(Stamped(AudioGeneration).new, span)
      end
    end
  end
end
