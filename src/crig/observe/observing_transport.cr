require "uri"
require "../http_client"
require "../provider_error"
require "../wire/encoded"
require "../wire/opened"
require "../wire/transport"
require "./attempt_observation"
require "./request_secrets"
require "./scrubbed_headers"

module Crig
  module Observe
    # A transport decorator that records what each send observed (upstream
    # `AdapterSlot`/`AdapterAttempt` over `driver::HttpTransport`, #2502): the
    # request's declared route and credentials, the reply's status and
    # allowlisted headers, its request id, the facts its wire's projector reads
    # off every framed payload, and where a failure was read. The inner
    # transport's reply is handed on unchanged.
    #
    # A send the exchange names an `AdapterContext` for *publishes*: the transport
    # opens the attempt from that context and every fact — the reply's status, the
    # projector's facts, the ending the driver closes it with — reaches the
    # observation log as it happens, which is upstream's bus publication. A send
    # nobody observes has no log to write into, so it is kept as a value in
    # `attempts` instead; one send is never both.
    class ObservingTransport(T)
      include Crig::Wire::Transport

      # Every attempt this transport sent *without* a provider context, in order:
      # a send the exchange names a context for is published to the observation log
      # instead, so one send is never described twice.
      getter attempts : Array(AttemptObservation)

      def initialize(@inner : T, @secrets : Array(String) = [] of String)
        @attempts = [] of AttemptObservation
      end

      # Send the payload and hand the reply on. The attempt is recorded when
      # the reply is first read, so a reply that is never polled reports no
      # attempt (upstream installs the attempt when the opening is polled).
      def send(
        payload : Crig::Wire::Encoded,
        exchange : Crig::Wire::Exchange,
      ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
        method = payload.request.method
        route = payload.route || concrete_route(payload.request)
        observation = exchange.observation
        opening = @inner.send(payload, exchange)
        Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(
          -> { open(opening, payload, method, route, observation) }
        )
      end

      private def open(
        opening : Crig::Wire::Opening(Crig::HttpClient::WireFrame),
        payload : Crig::Wire::Encoded,
        method : String,
        route : String,
        observation : Crig::Observe::AdapterContext? = nil,
      ) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
        attempt = AttemptObservation.new(method, route, @secrets + Crig::Observe.request_secrets(payload.request))
        # An observed send publishes as it happens; only a send nobody observes is
        # kept as a value here.
        @attempts << attempt unless observation
        begin
          # The exchange's context is how an observed call is recorded: the
          # transport opens the attempt, the driver closes it.
          adapter = observation.try(&.begin(method, route))
          attempt.adapter = adapter
          opened = opening.open
          attempt.status = opened.status
          if status = opened.status
            # The reply's allowlisted headers are analysis: volatile diagnostics
            # a comparison strips, never semantics.
            headers = opened.headers.try { |reply| Crig::Observe.scrubbed_headers(reply, attempt.secrets) }
            attempt.headers = headers
            adapter.try(&.response(status, headers))
          end
          attempt.request_id = opened.request_id
          # The reply's frames are projected; every fact the inner transport
          # stated rides along (`Opened#with_frames`).
          opened.with_frames(Projected.new(opened.frames, payload, attempt))
        rescue error : Crig::ProviderError
          attempt.boundary = error.boundary
          record_failure_response(error, attempt)
          project_failure(error, payload, attempt)
          raise error
        end
      end

      # A failed reply is still a reply: when the failure carries the status it
      # arrived under, the attempt records that boundary fact — with the
      # allowlisted headers — before the error is reported
      # (upstream `AdapterSlot::fail`).
      private def record_failure_response(
        error : Crig::ProviderError,
        attempt : AttemptObservation,
      ) : Nil
        status = error.provider_response_status
        return unless status

        attempt.status = status
        headers = error.provider_response_headers.try { |reply| Crig::Observe.scrubbed_headers(reply, attempt.secrets) }
        attempt.headers = headers
        attempt.adapter.try(&.response(status, headers))
      end

      # A failed reply's body is still observed: project it frame by frame, so
      # an envelope that reported usage or a verdict is not lost.
      private def project_failure(
        error : Crig::ProviderError,
        payload : Crig::Wire::Encoded,
        attempt : AttemptObservation,
      ) : Nil
        body = error.provider_response_body
        return unless body
        return unless projection = payload.projection

        payload.framing.split(body.to_slice).each do |frame|
          analysis_only = payload.analysis_only.try(&.call(frame)) == true
          attempt.frames += 1 unless analysis_only
          projection.call(payload_bytes(frame), attempt.sink)
        end
      end

      private def concrete_route(request : HTTP::Request) : String
        URI.parse(request.resource).path.presence || "/"
      end

      private def payload_bytes(frame : Crig::HttpClient::WireFrame) : Bytes
        if text = frame.text
          text.to_slice
        else
          frame.bytes || Bytes.empty
        end
      end

      # The inner reply's frames, projecting each payload before the decoder
      # sees it. An analysis-only frame is projected but does not advance the
      # observation's frame position.
      private class Projected
        include Iterator(Crig::HttpClient::WireFrame)

        @iterator : Iterator(Crig::HttpClient::WireFrame)

        def initialize(
          frames : Enumerable(Crig::HttpClient::WireFrame),
          @payload : Crig::Wire::Encoded,
          @attempt : AttemptObservation,
        )
          @iterator = frames.each
        end

        def next
          frame = @iterator.next
          return stop if frame.is_a?(Iterator::Stop)

          project(frame)
          frame
        end

        private def project(frame : Crig::HttpClient::WireFrame) : Nil
          analysis_only = @payload.analysis_only.try(&.call(frame)) == true
          @attempt.frames += 1 unless analysis_only
          return unless projection = @payload.projection

          projection.call(payload_bytes(frame), @attempt.sink)
        end

        private def payload_bytes(frame : Crig::HttpClient::WireFrame) : Bytes
          if text = frame.text
            text.to_slice
          else
            frame.bytes || Bytes.empty
          end
        end
      end
    end
  end
end
