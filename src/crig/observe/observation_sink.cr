require "./adapter_event"
require "./adapter_verdict"
require "./attempt_observation"

module Crig
  module Observe
    # Where an observation projector writes the facts it reads off a payload
    # (upstream `observe::adapter::ObservationSink`, #2502). Text it forwards
    # must go through `scrub`: a payload can echo credentials.
    class ObservationSink
      def initialize(@attempt : AttemptObservation)
        @pending_response_id = nil
      end

      # Record one projected fact.
      def emit(event : AdapterEvent) : Nil
        @attempt.emit(event)
      end

      # Record the provider's verdict, and the response id it named. A verdict
      # that says nothing does not manufacture an event; a response id waits
      # for the next verdict.
      def provider(verdict : AdapterVerdict, response_id : String? = nil) : Nil
        if response_id
          @pending_response_id = response_id
        end
        return if verdict.default?

        pending = @pending_response_id
        @pending_response_id = nil
        @attempt.emit(AdapterEvent.provider(verdict, pending))
      end

      # Bound and redact diagnostic text from the payload.
      def scrub(value : String) : String
        @attempt.text(value)
      end

      @pending_response_id : String?
    end
  end
end
