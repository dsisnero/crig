require "../wire/operation"
require "../wire/call"
require "../completion"
require "../streaming/event"
require "../telemetry/span_builder"
require "./finish"
require "./turn"

module Crig
  module Operation
    # Generating an assistant turn, unary or streamed (upstream
    # `operation::Completion`, #2538): its request is a completion request,
    # its events are the stream vocabulary, its end is the provider's
    # `Finish`, and its response is the folded completion response.
    #
    class Completion < Crig::Wire::Operation
      alias Request = Crig::Completion::Request::CompletionRequest
      alias Event = Crig::Streaming::StreamEvent
      alias End = Finish
      alias Response = Crig::Completion::CompletionResponse(JSON::Any)
      alias Fold = Turn

      # The fold of a reply from the wire's provider, under the call's
      # canonical completion span (named by the request's model override, else
      # the wire's, and by the endpoint's own operation when it has one). Its
      # system instructions are recorded only when the request opted in.
      def fold(request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) || default_telemetry(call.mode)
        model = request.model || call.wire.model || ""
        span = Crig::Telemetry::SpanBuilder.new(call.wire.name, model, telemetry)
          .system_instructions(request.system_instructions, request.record_telemetry_content)
          .build
        call.instrument(span)
        Fold.new(call.wire.name, span)
      end

      # A completion in each mode: `chat` for a unary reply, `chat_streaming`
      # for a streamed one.
      private def default_telemetry(mode : Crig::Wire::Mode) : Crig::Telemetry::GenAiOperation
        mode.streaming? ? Crig::Telemetry::GenAiOperation::ChatStreaming : Crig::Telemetry::GenAiOperation::Chat
      end
    end
  end
end
