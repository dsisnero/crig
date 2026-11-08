require "../wire/operation"
require "../wire/call"
require "../transcription"
require "../telemetry/span_builder"
require "./stamped"
require "./traced"

module Crig
  module Operation
    # Transcribing audio (upstream `operation::Transcription`, #2390/#2538):
    # the request names the audio and its options, the provider answers with a
    # transcript, and the fold stamps the driver's facts on it under the
    # canonical transcription span.
    #
    # Upstream gates the image and audio operations behind their features;
    # Crystal has none, so all three are always compiled.
    class Transcription < Crig::Wire::Operation
      alias Request = Crig::TranscriptionRequest
      alias Event = Crig::Wire::Infallible
      alias End = Crig::TranscriptionResponse
      alias Response = Crig::TranscriptionResponse
      alias Fold = Crig::Operation::Traced(Transcription, Stamped(Transcription))

      # The stamping fold, recording the response on the call's canonical
      # transcription span.
      def fold(_request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) ||
                    Crig::Telemetry::GenAiOperation::Transcription
        span = Crig::Telemetry::SpanBuilder.new(
          call.wire.name,
          call.wire.model || "",
          telemetry,
        ).build
        call.instrument(span)
        Fold.new(Stamped(Transcription).new, span)
      end
    end
  end
end
