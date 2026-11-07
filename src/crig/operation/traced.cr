require "tracing"
require "../wire/fold"
require "../wire/reply"

module Crig
  module Operation
    # A fold whose response is recorded on the call's telemetry span (upstream
    # `operation::Traced`, #2390): absorbing delegates to the inner fold, and
    # finishing delegates and then records the response's identity and usage
    # on the span the call runs under.
    class Traced(Op, F)
      include Crig::Wire::Fold

      # The fold doing the operation's work.
      getter inner : F
      # The span the call runs under.
      getter span : Tracing::Span

      def initialize(@inner : F, @span : Tracing::Span)
      end

      def absorb(event : Op::Event) : Nil
        @inner.absorb(event)
      end

      def finish(end_value : Op::End, reply : Crig::Wire::Reply) : Op::Response
        response = @inner.finish(end_value, reply)
        record(response)
        response
      end

      def close(items) : Nil
        @inner.close(items)
      end

      private def record(response) : Nil
        @span.record_response(response.response_id, response.model, response.usage)
      end
    end
  end
end
