require "../effect/outcome"
require "../provider_error"
require "../streaming/relayed"

module Crig
  module Serve
    # The fold a unary consumer, a record, or a layer's verdict takes from a
    # stream (upstream `serve::StreamTap`, #2538): the response the stream ends
    # with, yielded once.
    #
    # Upstream's tap also yields a failure, because its stream items are
    # `Result<Relayed, ErrorReport>` and its first error item is the outcome. The
    # port's relays raise an in-band failure when the item is pulled, so the tap
    # never sees one: a failure is the fold's own ending, and `Reply#into_outcome`
    # reports it (documented divergence).
    class StreamTap
      def initialize
        @finished = false
      end

      # The stream's outcome once: the response it ends with. Every later call
      # returns nil, so nothing after the terminal is a second answer.
      def observe(item : Crig::Streaming::Relayed) : Crig::Effect::Outcome?
        return if @finished

        case item.kind
        in .origin?, .item?
          nil
        in .done?
          response = item.response
          if response.nil?
            raise Crig::ProviderError.response("a relayed terminal carries its response")
          end

          @finished = true
          Crig::Effect::Outcome.completion(response)
        end
      end
    end
  end
end
