require "../wire/operation"

module Crig
  module Driver
    # One step of a local runtime's reply (upstream `driver::local::Step`, #2538):
    # an event the runtime built, a payload this port does not model, or the
    # runtime's end.
    #
    # The operation and its `Event`/`End` are type parameters rather than lookups
    # through the operation: Crystal resolves `Operation::Event` in a method
    # signature, but not in an instance variable's type, and a step *is* those three
    # payloads. For an operation whose events the runtime builds, `Event` is
    # `Wire::Infallible`, so only the unknown and end steps have inhabitants.
    struct Step(Operation, EventT, EndT)
      enum Kind
        # An event of the reply.
        Event
        # A payload the runtime does not model.
        Unknown
        # The runtime's end of the reply.
        End
      end

      getter kind : Kind
      # The event, when this step carries one.
      getter event : EventT?
      # The unmodeled payload, when this step carries one.
      getter unknown : Crig::Streaming::UnknownPayload?
      # The runtime's end, when this step is the last one.
      getter end_value : EndT?

      private def initialize(
        @kind : Kind,
        @event : EventT? = nil,
        @unknown : Crig::Streaming::UnknownPayload? = nil,
        @end_value : EndT? = nil,
      )
      end

      # An event of the reply.
      def self.event(event : EventT) : self forall Operation, EventT, EndT
        new(Kind::Event, event: event)
      end

      # A payload the runtime does not model.
      def self.unknown(payload : Crig::Streaming::UnknownPayload) : self forall Operation, EventT, EndT
        new(Kind::Unknown, unknown: payload)
      end

      # The runtime's end of the reply.
      def self.end_value(end_value : EndT) : self forall Operation, EventT, EndT
        new(Kind::End, end_value: end_value)
      end
    end
  end
end
