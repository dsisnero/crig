require "../provider_error"
require "./adapter_error_boundary"
require "./adapter_context"
require "./adapter_event"

module Crig
  module Observe
    # What one transport attempt was observed to be (upstream
    # `observe::adapter::AdapterAttempt`, #2502), kept as a value the port can
    # read instead of a bus event: the request's method and declared route, the
    # reply's status, allowlisted headers and request id, the facts a projector
    # read off its frames, and where the attempt ended.
    class AttemptObservation
      # HTTP method the attempt sent.
      getter method : String
      # Provider-declared route template the attempt is grouped under, never a
      # credential-bearing URI.
      getter route : String
      # The secrets this attempt's diagnostics are scrubbed with.
      getter secrets : Array(String)
      # Facts a projector read off the attempt's payloads, in order.
      getter events : Array(AdapterEvent)
      # The reply's status, when it arrived.
      getter status : Int32?
      # The reply's transport request id, when it named one.
      getter request_id : String?
      # The reply's allowlisted headers, each value scrubbed (upstream's
      # `response_with_headers` analysis), when the reply arrived.
      getter headers : Hash(String, String)?
      # Where the attempt failed, when it did.
      getter boundary : AdapterErrorBoundary?
      # Complete frames projected, excluding provider-recognized analysis-only
      # frames.
      property frames : Int32
      # A response id an ID-only payload named, waiting for the next verdict
      # (upstream keeps it on the attempt, not the sink).
      property pending_response_id : String?

      def initialize(
        @method : String,
        @route : String,
        @secrets : Array(String) = [] of String,
      )
        @events = [] of AdapterEvent
        @status = nil
        @request_id = nil
        @headers = nil
        @boundary = nil
        @frames = 0
        @pending_response_id = nil
      end

      def status=(status : Int32?) : Nil
        @status = status
      end

      def request_id=(request_id : String?) : Nil
        @request_id = request_id
      end

      def headers=(headers : Hash(String, String)?) : Nil
        @headers = headers
      end

      def boundary=(boundary : AdapterErrorBoundary?) : Nil
        @boundary = boundary
      end

      # Record one projected fact.
      def emit(event : AdapterEvent) : Nil
        @events << event
      end

      # The attempt fact this send also reports through, when the call was
      # observed under an `AdapterContext` (upstream's slot). Nil when the send
      # is only kept as a value.
      property adapter : AdapterAttempt? = nil

      # The sink a projector writes through for this attempt. A fact goes to the
      # value record always, and to the observation log as well when this send is
      # observed.
      def sink : ObservationSink
        ObservationSink.new(self, @adapter)
      end

      # Bound and redact diagnostic text from a payload (upstream
      # `AdapterAttempt::text`): a payload can echo credentials.
      def text(value : String) : String
        Crig::Observe.scrub_diagnostic(value, @secrets)
      end
    end
  end
end
