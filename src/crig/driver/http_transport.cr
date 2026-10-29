require "http/client"
require "json"
require "uri"
require "../http_client"
require "../completion"
require "../wire/encoded"
require "../wire/exchange"
require "../wire/opened"
require "../wire/transport"

module Crig
  module Driver
    # The HTTP transport (upstream `driver/http_transport.rs`, #2538): any
    # `HttpClient::HttpClientExt` sends a wire's `Encoded` request and delivers
    # the reply as `HttpClient::WireFrame`s. It owns every HTTP concern a wire
    # and a decoder must not: the content-type default, the event-stream
    # `Accept` header, the content-type check an SSE wire asks for, the provider
    # request id, the status and headers a failure keeps, the whole body as a
    # unary reply's document, and framing the body into frames.
    #
    # Nothing is sent until the opening is read. A request the transport cannot
    # send in the exchange's mode fails the opening; a failure after the reply
    # opened ends its frames. Upstream reports that in-band through
    # `Result<WireFrame, ProviderError>`; Crystal's frames carry no error, so a
    # mid-reply failure is raised by the frame iterator (the same reading the
    # ported `Streamed` documents). Failures are `CompletionError`s with the
    # status, headers and request id of the reply they report, standing in for
    # upstream's unified `ProviderError` until Phase 4.
    class HttpTransport(C)
      include Crig::Wire::Transport

      # Bytes of a rejected streamed reply's body kept on the error; a longer
      # reply is cut there.
      REJECTED_BODY_LIMIT = 1 << 20
      # Chunks read off a rejected streamed reply before giving up on it, so a
      # client that keeps yielding empty chunks cannot hold the opener.
      REJECTED_CHUNK_LIMIT = 4096

      # What one send learned about its reply.
      private record Sent,
        status : Int32,
        headers : HTTP::Headers,
        body : Bytes,
        request_id : String?

      # A reply's content type that is not the event stream an SSE wire asked
      # for, with the type it named (`nil` when it named none).
      private record ContentTypeFailure, content_type : String?

      def initialize(@client : C)
      end

      def send(
        payload : Crig::Wire::Encoded,
        exchange : Crig::Wire::Exchange,
      ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
        framing = payload.framing
        # A whole reply has nothing to stream: it is read as a unary one is, so
        # its document is a fact of the reply in both modes.
        streamed = exchange.mode.streaming? && framing != Crig::HttpClient::Framing::Whole
        request = outgoing(payload, framing)
        path = request_path(request)

        if streamed && payload.body.multipart?
          return failed(streamed_multipart_error)
        end

        client = @client
        Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(
          -> { streamed ? streamed_reply(client, request, payload, path) : unary_reply(client, request, payload, path) }
        )
      end

      # The request the client is handed: the wire's target and headers, with
      # this transport's HTTP defaults.
      private def outgoing(payload : Crig::Wire::Encoded, framing : Crig::HttpClient::Framing) : HTTP::Request
        headers = payload.request.headers.dup
        # A byte body defaults to JSON, including a bodyless `GET`; an explicit
        # type the wire set wins.
        if payload.body.bytes? && !headers.has_key?("Content-Type")
          headers["Content-Type"] = "application/json"
        end
        # An SSE wire asks for an event stream unless it named its own `Accept`.
        if framing.sse? && !headers.has_key?("Accept")
          headers["Accept"] = "text/event-stream"
        end
        HTTP::Request.new(payload.request.method, payload.request.resource, headers, nil, payload.request.version)
      end

      # Send a buffered request and frame its whole body.
      private def unary_reply(
        client : C,
        request : HTTP::Request,
        payload : Crig::Wire::Encoded,
        path : String,
      ) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
        sent = fetch(client, request, payload)
        if failure = wrong_content_type(sent.headers, payload.framing, payload.relaxed_content_type?)
          raise rejected_content_type(failure, sent.status, sent.headers, sent.request_id)
        end

        Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
          payload.framing.split(sent.body),
          request_id: sent.request_id,
          status: sent.status,
          headers: sent.headers,
          route: path,
          # A wire whose unary reply is an event stream has no whole document.
          document: parse_document(sent.body),
        )
      end

      # Open a streamed reply and frame its body as it arrives.
      private def streamed_reply(
        client : C,
        request : HTTP::Request,
        payload : Crig::Wire::Encoded,
        path : String,
      ) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
        bytes = payload.body.bytes || Bytes.empty
        result = client.send_streaming(request, bytes)
        if error = result.error
          raise transport_failure(error, payload.request_id_header)
        end
        response = result.value || raise Crig::Completion::CompletionError.http_error(
          Crig::HttpClient::Error.protocol("the client answered a streamed send with no reply")
        )

        # Any status but 200 is a reply the driver will not stream, a 204
        # included: a status is a status.
        if response.status_code != 200
          raise rejected_stream(response, payload.request_id_header)
        end
        request_id = request_id_from(response.headers, payload.request_id_header)
        if failure = wrong_content_type(response.headers, payload.framing, payload.relaxed_content_type?)
          raise rejected_content_type(failure, response.status_code, response.headers, request_id)
        end

        Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
          Frames.new(
            response.stream,
            payload.framing,
            ->(transport_error : Crig::HttpClient::Error) { transport_failure(transport_error, payload.request_id_header) },
          ),
          request_id: request_id,
          status: response.status_code,
          headers: response.headers,
          route: path,
        )
      end

      # Send a buffered request and read its whole body, rejecting a non-success
      # reply with the facts it carries.
      private def fetch(client : C, request : HTTP::Request, payload : Crig::Wire::Encoded) : Sent
        result =
          if form = payload.body.multipart
            client.send_multipart(request, form)
          else
            client.send(request, payload.body.bytes || Bytes.empty)
          end
        if error = result.error
          raise transport_failure(error, payload.request_id_header)
        end
        response = result.value || raise Crig::Completion::CompletionError.http_error(
          Crig::HttpClient::Error.protocol("the client answered a send with no reply")
        )

        headers = response.headers
        request_id = request_id_from(headers, payload.request_id_header)
        body = read_body(response.body, payload.request_id_header)
        # A non-success status is the provider's verdict, so it is reported as
        # the reply it came with, not as a transport fault.
        unless (200..299).includes?(response.status_code)
          raise rejected_reply(response.status_code, body, headers, request_id)
        end
        Sent.new(response.status_code, headers, body, request_id)
      end

      private def read_body(
        lazy : Crig::HttpClient::LazyBody(Bytes),
        request_id_header : String?,
      ) : Bytes
        result = lazy.receive
        if error = result.error
          raise transport_failure(error, request_id_header)
        end
        result.value || Bytes.empty
      end

      # The provider's transport request id, when the wire names such a header
      # and the reply carries a non-empty value.
      private def request_id_from(headers : HTTP::Headers, header : String?) : String?
        return unless name = header
        headers[name]?.try(&.strip).presence
      end

      # Whether a reply's content type is not the event stream an SSE wire asked
      # for: the framer would silently produce no frames, which reads as
      # truncation rather than as the wrong endpoint. A reply that names no
      # content type at all is accepted only by a wire that opted in.
      private def wrong_content_type(
        headers : HTTP::Headers,
        framing : Crig::HttpClient::Framing,
        relaxed : Bool,
      ) : ContentTypeFailure?
        return unless framing.sse?

        content_type = headers["Content-Type"]?
        return ContentTypeFailure.new(nil) if content_type.nil? && !relaxed
        return if content_type.nil?
        return if event_stream?(content_type)

        ContentTypeFailure.new(content_type)
      end

      private def event_stream?(content_type : String) : Bool
        mime = content_type.split(';', 2)[0].try(&.strip.downcase)
        mime == "text/event-stream"
      end

      private def parse_document(body : Bytes) : JSON::Any?
        return if body.empty?

        JSON.parse(String.new(body))
      rescue JSON::ParseException
        nil
      end

      # The concrete request path. Observation groups attempts under the wire's
      # declared route instead (upstream's `declared`); that belongs with the
      # observation adapter (Phase 6).
      private def request_path(request : HTTP::Request) : String
        URI.parse(request.resource).path.presence || "/"
      end

      # A non-success reply, preserved whole: its status, its body, the headers
      # that name the request id, and the request id itself.
      private def rejected_reply(
        status : Int32,
        body : Bytes,
        headers : HTTP::Headers,
        request_id : String?,
      ) : Crig::Completion::CompletionError
        Crig::Completion::CompletionError
          .from_http_response_with_request_id(status, Crig::HttpClient.decode_text(body), request_id)
          .with_response_headers(headers)
      end

      # A reply the transport refused to stream, read to its end (bounded in
      # bytes and chunks) so the provider's body rides on the error.
      private def rejected_stream(
        response : Crig::HttpClient::StreamingResponse,
        request_id_header : String?,
      ) : Crig::Completion::CompletionError
        body = read_rejected_body(response)
        rejected_reply(
          response.status_code,
          body,
          response.headers,
          request_id_from(response.headers, request_id_header),
        )
      end

      private def read_rejected_body(response : Crig::HttpClient::StreamingResponse) : Bytes
        bytes = Bytes.empty
        chunks = 0
        while result = response.stream.receive?
          chunks += 1
          if chunk = result.value
            room = REJECTED_BODY_LIMIT - bytes.size
            bytes += chunk[0, Math.min(chunk.size, room)] if room > 0
          end
          break if bytes.size >= REJECTED_BODY_LIMIT || chunks >= REJECTED_CHUNK_LIMIT
        end
        bytes
      end

      # A reply that is not the event stream the wire asked for: the status and
      # headers still say what the provider answered with.
      private def rejected_content_type(
        failure : ContentTypeFailure,
        status : Int32,
        headers : HTTP::Headers,
        request_id : String?,
      ) : Crig::Completion::CompletionError
        named = (failure.content_type || "").inspect
        provider_response = Crig::ProviderResponseError.new(status: status, headers: headers)
          .with_provider_request_id(request_id)
        Crig::Completion::CompletionError.new(
          "HttpError: invalid content type was returned: #{named}",
          Crig::Completion::CompletionError::Kind::HttpError,
          provider_response: provider_response,
        )
      end

      # The transport's own failure: a reply it reported as an error keeps the
      # status, body and headers it names; a response-less failure is an HTTP
      # error.
      private def transport_failure(
        error : Crig::HttpClient::Error,
        request_id_header : String?,
      ) : Crig::Completion::CompletionError
        if status = error.non_success_status
          headers = error.non_success_headers
          request_id = headers.try { |named| request_id_from(named, request_id_header) }
          return Crig::Completion::CompletionError
            .from_http_response_with_request_id(status, error.non_success_body || "", request_id)
            .with_response_headers(headers)
        end

        Crig::Completion::CompletionError.http_error(error)
      end

      private def streamed_multipart_error : Crig::Completion::CompletionError
        Crig::Completion::CompletionError.invalid_request("a multipart request cannot open a streamed reply")
      end

      private def failed(error : Exception) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
        Crig::Wire::Opening(Crig::HttpClient::WireFrame).failed(error)
      end

      # A streamed reply's frames: each chunk is framed as it arrives, and the
      # framer's tail is flushed at EOF. The reply's failure is raised once and
      # reported from then on.
      private class Frames
        include Iterator(Crig::HttpClient::WireFrame)

        @pending : Array(Crig::HttpClient::WireFrame)
        @sse : Crig::HttpClient::SseFramer?
        @ndjson : Crig::HttpClient::NdjsonFramer?
        @done : Bool
        @failure : Crig::Completion::CompletionError?

        def initialize(
          @stream : Crig::HttpClient::Stream(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error)),
          framing : Crig::HttpClient::Framing,
          @on_error : Proc(Crig::HttpClient::Error, Crig::Completion::CompletionError),
        )
          @pending = [] of Crig::HttpClient::WireFrame
          @sse = framing.sse? ? Crig::HttpClient::SseFramer.new : nil
          @ndjson = framing.ndjson? ? Crig::HttpClient::NdjsonFramer.new : nil
          @done = false
          @failure = nil
        end

        def next : Crig::HttpClient::WireFrame | Iterator::Stop
          if failure = @failure
            raise failure
          end
          loop do
            return @pending.shift unless @pending.empty?
            return stop if @done

            case result = @stream.receive?
            when nil
              @done = true
              flush
            else
              if error = result.error
                conclude(@on_error.call(error))
              else
                feed(result.value || Bytes.empty)
              end
            end
          end
        end

        private def conclude(failure : Crig::Completion::CompletionError) : NoReturn
          @done = true
          @failure = failure
          raise failure
        end

        private def feed(chunk : Bytes) : Nil
          if sse = @sse
            sse.push(chunk).each do |event|
              # A heartbeat carries no payload: it is not a frame.
              @pending << Crig::HttpClient::WireFrame.text(event.data) unless event.data.strip.empty?
            end
          elsif ndjson = @ndjson
            ndjson.push(chunk).each { |line| @pending << Crig::HttpClient::WireFrame.from_bytes(line) }
          end
        end

        private def flush : Nil
          # The grammar dispatches only on a blank line: an unterminated
          # trailing event is not a frame, while NDJSON permits a final line.
          if ndjson = @ndjson
            if line = ndjson.finish
              @pending << Crig::HttpClient::WireFrame.from_bytes(line) unless line.empty?
            end
          end
        end
      end
    end
  end
end
