require "../wire/decoder"
require "../wire/flow"
require "../wire/out"
require "./step"

module Crig
  module Driver
    # The decoder of a local wire (upstream `driver::local::Steps`, #2538): every
    # step is written as it is.
    #
    # `classify` models every step; `decode` writes it into the reply's writer — an
    # event as an event, an unmodeled payload as an unknown item, and the runtime's
    # step as the end. A reply the runtime stops without ending is truncated, which
    # is the inherited `eof`.
    #
    # The operation's `Event`, `End` and `Fold` are type parameters: a superclass
    # clause cannot look them up through the operation, and `Local#decoder` supplies
    # them.
    class Steps(Operation, EventT, EndT, FoldT) < Crig::Wire::Decoder(
      Operation,
      Step(Operation, EventT, EndT),
      Step(Operation, EventT, EndT),
      Crig::Wire::Out(Operation, EventT, EndT, FoldT),
    )
      def classify(frame : Step(Operation, EventT, EndT)) : Crig::Wire::WireEvent(Step(Operation, EventT, EndT))
        Crig::Wire::WireEvent(Step(Operation, EventT, EndT)).known(frame)
      end

      def decode(
        event : Step(Operation, EventT, EndT),
        writer : Crig::Wire::Out(Operation, EventT, EndT, FoldT),
      ) : Crig::Wire::Flow
        step = event
        case step.kind
        in .event?
          event = step.event
          raise Crig::ProviderError.response("a local step marked as an event carries one") unless event

          writer.event(event)
          Crig::Wire::Flow::More
        in .unknown?
          payload = step.unknown
          raise Crig::ProviderError.response("a local step marked as unknown carries one") unless payload

          writer.unknown(payload)
          Crig::Wire::Flow::More
        in .end?
          end_value = step.end_value
          raise Crig::ProviderError.response("a local step marked as the end carries one") unless end_value

          writer.end(end_value)
        end
      end
    end
  end
end
