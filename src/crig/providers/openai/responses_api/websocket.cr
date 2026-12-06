require "http/web_socket"
require "uri"
require "../../internal/log_target"
require "./websocket_connection"

module Crig
  module Providers
    module OpenAI
      enum ResponsesWebSocketDoneEventKind
        ResponseDone
      end

      enum ResponsesWebSocketErrorEventKind
        Error
      end

      struct ResponsesWebSocketErrorPayload
        include JSON::Serializable
        getter code : String?
        getter message : String?
        include JSON::Serializable::Unmapped

        def initialize(@code : String? = nil, @message : String? = nil)
        end

        def to_s(io : IO) : Nil
          if code = @code
            if message = @message
              io << code << ": " << message
            else
              io << code
            end
          else
            io << (@message || "OpenAI websocket error")
          end
        end
      end

      struct ResponsesWebSocketErrorEvent
        getter kind : ResponsesWebSocketErrorEventKind
        getter error : ResponsesWebSocketErrorPayload

        def initialize(@kind : ResponsesWebSocketErrorEventKind, @error : ResponsesWebSocketErrorPayload)
        end

        def self.from_json_value(value : JSON::Any) : self
          new(ResponsesWebSocketErrorEventKind::Error, ResponsesWebSocketErrorPayload.from_json(value["error"].to_json))
        end

        def to_s(io : IO) : Nil
          @error.to_s(io)
        end
      end

      struct ResponsesWebSocketDoneEvent
        getter kind : ResponsesWebSocketDoneEventKind
        getter response : JSON::Any

        def initialize(@kind : ResponsesWebSocketDoneEventKind, @response : JSON::Any)
        end

        def self.from_json_value(value : JSON::Any) : self
          new(ResponsesWebSocketDoneEventKind::ResponseDone, value["response"])
        end

        def response_id : String?
          @response["id"]?.try(&.as_s?)
        end
      end

      enum ResponsesWebSocketEventKind
        Response
        Item
        Error
        Done
        Unknown
      end

      # A server event emitted by OpenAI WebSocket mode (upstream
      # `ResponsesWebSocketEvent`): the event's raw kind and payload, decided by
      # the wire's one classifier, so a socket turn and an HTTP turn read the
      # same frames the same way.
      struct ResponsesWebSocketEvent
        getter kind : ResponsesWebSocketEventKind
        # The event's `type` for a response lifecycle event
        # (`response.completed`), as the provider sent it.
        getter response_kind : String?
        # The response object a lifecycle event carries, as the provider sent it.
        getter response : JSON::Any?
        # A streaming item or delta event, as the provider sent it.
        getter item : JSON::Any?
        getter error : ResponsesWebSocketErrorEvent?
        getter done : ResponsesWebSocketDoneEvent?
        # An event this client does not model, retained for passthrough.
        getter unknown : Crig::Streaming::UnknownPayload?

        def initialize(
          @kind : ResponsesWebSocketEventKind,
          @response_kind : String? = nil,
          @response : JSON::Any? = nil,
          @item : JSON::Any? = nil,
          @error : ResponsesWebSocketErrorEvent? = nil,
          @done : ResponsesWebSocketDoneEvent? = nil,
          @unknown : Crig::Streaming::UnknownPayload? = nil,
        )
        end

        def self.response(kind : String, response : JSON::Any) : self
          new(ResponsesWebSocketEventKind::Response, response_kind: kind, response: response)
        end

        def self.item(payload : JSON::Any) : self
          new(ResponsesWebSocketEventKind::Item, item: payload)
        end

        def self.error(event : ResponsesWebSocketErrorEvent) : self
          new(ResponsesWebSocketEventKind::Error, error: event)
        end

        def self.done(event : ResponsesWebSocketDoneEvent) : self
          new(ResponsesWebSocketEventKind::Done, done: event)
        end

        def self.unknown(payload : Crig::Streaming::UnknownPayload) : self
          new(ResponsesWebSocketEventKind::Unknown, unknown: payload)
        end

        # Whether a lifecycle event of `kind` ends the turn.
        def self.terminal_kind?(kind : String?) : Bool
          case kind
          when "response.completed", "response.failed", "response.incomplete" then true
          else                                                                     false
          end
        end

        def response_id : String?
          case @kind
          in .response?                 then @response.try { |value| value["id"]?.try(&.as_s?) }
          in .done?                     then @done.try(&.response_id)
          in .item?, .error?, .unknown? then nil
          end
        end

        # Whether this event ends the turn in flight.
        def terminal? : Bool
          case @kind
          when .done?, .error? then true
          when .response?      then self.class.terminal_kind?(@response_kind)
          else                      false
          end
        end

        # ameba:disable Naming/PredicateName
        def is_terminal : Bool
          terminal?
        end
        # ameba:enable Naming/PredicateName
      end

      struct ResponsesWebSocketCreateOptions
        include JSON::Serializable
        getter generate : Bool?

        def initialize(@generate : Bool? = nil)
        end

        def self.warmup : self
          new(false)
        end
      end

      struct ResponsesWebSocketSessionBuilder
        getter model : ResponsesCompletionModel
        getter connect_timeout : Time::Span?
        getter event_timeout : Time::Span?

        def initialize(@model : ResponsesCompletionModel, @connect_timeout : Time::Span? = 30.seconds, @event_timeout : Time::Span? = nil)
        end

        def connect_timeout(timeout : Time::Span) : self
          self.class.new(@model, timeout, @event_timeout)
        end

        def without_connect_timeout : self
          self.class.new(@model, nil, @event_timeout)
        end

        def event_timeout(timeout : Time::Span) : self
          self.class.new(@model, @connect_timeout, timeout)
        end

        def without_event_timeout : self
          self.class.new(@model, @connect_timeout, nil)
        end

        def connect : ResponsesWebSocketSession
          ResponsesWebSocketSession.connect(@model, @event_timeout)
        end
      end

      class ResponsesWebSocketSession
        # How many peer messages buffer between reads (a turn's frames and the
        # events that follow it).
        PEER_BUFFER = 1_024

        @previous_response_id : String?
        @pending_done_response_id : String?
        @in_flight_request : Crig::Completion::Request::CompletionRequest?
        @in_flight = false
        @closed = false
        @failed = false

        def self.connect(model : ResponsesCompletionModel, event_timeout : Time::Span?) : self
          url = Crig::Providers::OpenAI.websocket_url(model.client.base_url)
          headers = HTTP::Headers{
            "Authorization" => "Bearer #{model.client.api_key.token}",
          }
          new(model, open_upgrade(url, headers), event_timeout)
        end

        # Performs the websocket upgrade by hand so a refused handshake keeps
        # the status, headers, body, and request id of the ordinary HTTP
        # refusal response (upstream #2314, #2315, #2210). Crystal's
        # `HTTP::WebSocket.new` discards that response before raising.
        def self.open_upgrade(url : String, headers : HTTP::Headers) : HTTP::WebSocket
          uri = URI.parse(url)
          host = uri.hostname || raise Crig::ProviderError.request("OpenAI websocket URL has no host")
          tls = uri.scheme.in?("https", "wss")
          port = uri.port || (tls ? 443 : 80)
          path = uri.request_target

          transport = begin
            TCPSocket.new(host, port)
          rescue ex : Socket::Error
            # A failure that never reached a provider has no response to
            # preserve and must not pretend otherwise.
            raise Crig::ProviderError.http(Crig::HttpClient::Error.protocol("OpenAI websocket connection failed: #{ex.message}"))
          end
          socket = if tls
                     context = OpenSSL::SSL::Context::Client.new
                     OpenSSL::SSL::Socket::Client.new(transport, context: context, sync_close: true, hostname: host)
                   else
                     transport
                   end

          begin
            key = Base64.strict_encode(Random::Secure.random_bytes(16))
            handshake_headers = headers.dup
            handshake_headers["Host"] = "#{host}:#{port}"
            handshake_headers["Connection"] = "Upgrade"
            handshake_headers["Upgrade"] = "websocket"
            handshake_headers["Sec-WebSocket-Version"] = "13"
            handshake_headers["Sec-WebSocket-Key"] = key

            HTTP::Request.new("GET", path, handshake_headers).to_io(socket)
            socket.flush

            response = HTTP::Client::Response.from_io(socket, ignore_body: true)
            unless response.status.switching_protocols?
              body = read_refusal_body(socket, response.headers)
              raise Crig::ProviderError
                .from_http_response(response.status_code, body)
                .with_provider_request_id(refusal_request_id(response.headers))
                .with_response_headers(response.headers)
            end

            unless response.headers["Sec-WebSocket-Accept"]? == HTTP::WebSocket::Protocol.key_challenge(key)
              raise Crig::ProviderError.http(Crig::HttpClient::Error.protocol("OpenAI websocket handshake did not verify the challenge"))
            end

            HTTP::WebSocket.new(HTTP::WebSocket::Protocol.new(socket, masked: true))
          rescue ex
            socket.close rescue nil
            raise ex
          end
        end

        private def self.read_refusal_body(socket : IO, headers : HTTP::Headers) : String
          if length = headers["Content-Length"]?.try(&.to_i?)
            buffer = Bytes.new(length)
            socket.read_fully(buffer)
            String.new(buffer)
          else
            socket.gets_to_end
          end
        rescue IO::Error
          ""
        end

        private def self.refusal_request_id(headers : HTTP::Headers) : String?
          headers["x-request-id"]? || headers["request-id"]?
        end

        # A session whose peer is `connection` — a scripted one in a test, a live
        # `HTTP::WebSocket` in production (`from_connection` is upstream's
        # `from_connection`; this is the seam that makes a turn testable without a
        # socket).
        def self.from_connection(
          model : ResponsesCompletionModel,
          connection : WebSocketConnection,
          event_timeout : Time::Span? = nil,
        ) : self
          new(model, connection, event_timeout)
        end

        def initialize(@model : ResponsesCompletionModel, socket : HTTP::WebSocket, @event_timeout : Time::Span? = nil)
          # The peer's messages buffer between reads, as a socket's receive
          # buffer does. A rendezvous channel (capacity 0) only works when the
          # writer runs in another fiber — a live socket's does, a scripted peer's
          # does not, and the session would deadlock inside its own `send`.
          @events = Channel(String | ClosedFrame).new(PEER_BUFFER)
          @connection = HttpWebSocketConnection.new(socket)
          wire_connection
        end

        def initialize(@model : ResponsesCompletionModel, @connection : WebSocketConnection, @event_timeout : Time::Span? = nil)
          # The peer's messages buffer between reads, as a socket's receive
          # buffer does. A rendezvous channel (capacity 0) only works when the
          # writer runs in another fiber — a live socket's does, a scripted peer's
          # does not, and the session would deadlock inside its own `send`.
          @events = Channel(String | ClosedFrame).new(PEER_BUFFER)
          wire_connection
        end

        private def wire_connection : Nil
          @connection.on_message { |message| @events.send(message) }
          @connection.on_close { |code, reason| @events.send(ClosedFrame.new(code, reason)) rescue nil }
          spawn { @connection.run }
        end

        # The failure a close frame mid-turn states (upstream
        # `websocket_frame_to_text`): the peer's own reason, or that it gave
        # none.
        def self.closed_message(reason : String?) : String
          stated = reason.try(&.strip).presence || "without a close reason"
          "The OpenAI websocket connection closed #{stated}"
        end

        # A close frame, with the peer's code and reason.
        record ClosedFrame, code : Int32, reason : String

        def previous_response_id : String?
          @previous_response_id
        end

        def clear_previous_response_id : Nil
          @previous_response_id = nil
        end

        def send(completion_request : Crig::Completion::Request::CompletionRequest) : Nil
          send_with_options(completion_request, ResponsesWebSocketCreateOptions.new)
        end

        def send_with_options(completion_request : Crig::Completion::Request::CompletionRequest, options : ResponsesWebSocketCreateOptions) : Nil
          ensure_open
          raise Crig::ProviderError.provider("An OpenAI websocket response is already in flight on this session") if @in_flight
          payload = websocket_turn(completion_request, options)
          Crig::Providers::Internal.trace_json(
            Crig::Providers::Internal::LogTarget::Completions,
            "OpenAI websocket request",
            payload,
          )
          @connection.send(payload.to_json)
          @in_flight_request = completion_request
          @in_flight = true
        end

        # One turn's `response.create` frame: the pinned Responses body, chained
        # to the last completed turn unless the caller stated its own.
        private def websocket_turn(
          completion_request : Crig::Completion::Request::CompletionRequest,
          options : ResponsesWebSocketCreateOptions,
        ) : JSON::Any
          body = @model.responses_wire.responses_request(completion_request, streaming: false, websocket: true).as_h
          body.delete("stream")
          if previous = @previous_response_id
            body["previous_response_id"] = JSON::Any.new(previous) unless body.has_key?("previous_response_id")
          end
          payload = {"type" => JSON::Any.new("response.create")}
          body.each { |key, value| payload[key] = value }
          if generate = options.generate
            payload["generate"] = JSON::Any.new(generate)
          end
          JSON::Any.new(payload)
        end

        def next_event : ResponsesWebSocketEvent
          ensure_open
          raise Crig::ProviderError.provider("No OpenAI websocket response is currently in flight on this session") unless @in_flight
          loop do
            payload = receive_payload
            event = begin
              Crig::Providers::OpenAI.parse_server_event(payload)
            rescue error : JSON::ParseException
              # A frame that is not JSON ends the turn as the unified decode
              # failure, and the session cannot be read again (upstream
              # `fail_session`).
              @failed = true
              @in_flight = false
              raise Crig::ProviderError.json(error)
            end
            next unless event
            if event.kind.done?
              done = event.done
              if done && @pending_done_response_id == done.response_id
                @pending_done_response_id = nil
                next
              end
            end
            update_state_for_event(event)
            return event
          end
        end

        def warmup(completion_request : Crig::Completion::Request::CompletionRequest) : String
          send_with_options(completion_request, ResponsesWebSocketCreateOptions.warmup)
          wait_for_completed_response["id"].as_s
        end

        def completion(completion_request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(JSON::Any)
          send(completion_request)
          decoded_turn
        end

        # The turn's terminal Responses document, once it states a terminal state.
        def wait_for_completed_response : JSON::Any
          loop do
            event = next_event
            case event.kind
            when .response?
              # Only a terminal lifecycle event answers the turn; a created or
              # in-progress one is the turn starting.
              next unless ResponsesWebSocketEvent.terminal_kind?(event.response_kind)

              response = event.response ||
                         raise Crig::ProviderError.provider("OpenAI websocket terminal event carried no response body")
              return Crig::Providers::OpenAI.terminal_response_document(response)
            when .done?
              done = event.done
              return Crig::Providers::OpenAI.terminal_response_document(done.response) if done
              raise Crig::ProviderError.provider("OpenAI websocket turn ended before a terminal response body was available")
            when .error?
              error = event.error
              raise Crig::ProviderError.from_provider_body(error.to_s) if error
              raise Crig::ProviderError.provider("OpenAI websocket turn ended with an empty websocket error payload")
            else
            end
          end
        end

        # The turn's reply, folded by the wire's own decoder: a socket turn and an
        # HTTP turn produce the same canonical response.
        private def decoded_turn : Crig::Completion::CompletionResponse(JSON::Any)
          document = wait_for_completed_response
          request = @in_flight_request ||
                    raise Crig::ProviderError.provider("No OpenAI websocket response is currently in flight on this session")
          Crig::Providers::OpenAI.decode_terminal_response(@model.responses_wire, request, document)
        end

        def close : Nil
          return if @closed
          @closed = true
          @connection.close
        end

        private def receive_payload : String
          if timeout = @event_timeout
            select
            when payload = @events.receive
              payload_to_string(payload)
            when timeout(timeout)
              @failed = true
              raise Crig::ProviderError.provider("Timed out waiting for the next OpenAI websocket event after #{timeout}")
            end
          else
            payload_to_string(@events.receive)
          end
        end

        private def payload_to_string(payload : String | ClosedFrame) : String
          case payload
          in String
            payload
          in ClosedFrame
            @closed = true
            raise Crig::ProviderError.provider(self.class.closed_message(payload.reason))
          end
        end

        private def ensure_open : Nil
          raise Crig::ProviderError.provider("The OpenAI websocket session is closed") if @closed || @failed
        end

        private def update_state_for_event(event : ResponsesWebSocketEvent) : Nil
          case event.kind
          when .response?
            response = event.response
            return unless response
            id = response["id"]?.try(&.as_s?)
            case event.response_kind
            when "response.completed"
              @previous_response_id = id
              @pending_done_response_id = id
              @in_flight = false
            when "response.failed", "response.incomplete"
              @previous_response_id = nil
              @pending_done_response_id = id
              @in_flight = false
            end
          when .done?
            done = event.done
            return unless done
            status = done.response["status"]?.try(&.as_s?)
            @previous_response_id = done.response_id if status == "completed"
            @previous_response_id = nil if {"failed", "incomplete", "cancelled"}.includes?(status)
            @pending_done_response_id = nil
            @in_flight = false
          when .error?
            @previous_response_id = nil
            @pending_done_response_id = nil
            @in_flight = false
          else
          end
        end
      end

      # One terminal Responses document as the single frame of a reply: the wire's
      # own classifier, decoder and fold then produce the canonical response an
      # HTTP turn would, with its provider items and usage.
      #
      # Nothing travels over a socket here — the socket *was* the transport, and
      # the session has already read the document it stated.
      private class TerminalResponsesTransport
        include Crig::Wire::Transport

        def initialize(@document : JSON::Any)
        end

        def send(
          _payload : Crig::Wire::Encoded,
          _exchange : Crig::Wire::Exchange,
        ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
          # The event an SSE reply ends with, carrying the same document.
          event = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "response.completed"
              json.field "response" { @document.to_json(json) }
            end
          end
          frame = Crig::HttpClient::WireFrame.text(event.to_json)
          Crig::Wire::Opening(Crig::HttpClient::WireFrame).ready(
            Crig::Wire::Opened(Crig::HttpClient::WireFrame).new([frame], document: @document)
          )
        end
      end

      # Fold one terminal Responses document into the canonical response, through
      # the wire's own decoder and fold: a host holding a whole reply (a
      # websocket turn, a stored document) reads it exactly as an HTTP turn's
      # frames are read.
      def self.decode_terminal_response(
        wire : Responses,
        request : Crig::Completion::Request::CompletionRequest,
        document : JSON::Any,
      ) : Crig::Completion::CompletionResponse(JSON::Any)
        Crig::Driver::Model.new(wire, TerminalResponsesTransport.new(document)).call(request)
      end

      # The document a terminal turn states, or the failure it states instead.
      def self.terminal_response_document(response : JSON::Any) : JSON::Any
        fields = response.as_h? || raise Crig::ProviderError.provider("OpenAI websocket terminal response is not a document")
        case fields["status"]?.try(&.as_s?)
        when "completed"
          response
        when "failed"
          error = fields["error"]?.try(&.as_h?)
          code = error.try(&.["code"]?).try(&.as_s?)
          message = error.try(&.["message"]?).try(&.as_s?)
          raise Crig::ProviderError.provider(
            if code && message
              "#{code}: #{message}"
            else
              message || "OpenAI websocket returned a failed response"
            end
          )
        when "incomplete"
          reason = fields["incomplete_details"]?.try(&.as_h?).try(&.["reason"]?).try(&.as_s?) || "unknown reason"
          raise Crig::ProviderError.response("OpenAI websocket response was incomplete: #{reason}")
        else
          raise Crig::ProviderError.provider("OpenAI websocket response ended with status #{fields["status"]?.try(&.as_s?) || "unknown"}")
        end
      end

      # Decode WebSocket error and done events, or delegate to the wire's one
      # classifier (upstream `parse_server_event`): a modelled frame becomes the
      # lifecycle response object or the item payload the provider sent, an
      # unmodelled one is retained for passthrough, and the provider's failure
      # is raised as its own body. A frame with no protocol payload returns nil.
      def self.parse_server_event(payload : String) : ResponsesWebSocketEvent?
        value = JSON.parse(payload)
        kind = value["type"]?.try(&.as_s?) || raise Crig::ProviderError.json(
          JSON::ParseException.new("an OpenAI websocket event names its type", 0, 0)
        )
        case kind
        when "error"
          ResponsesWebSocketEvent.error(ResponsesWebSocketErrorEvent.from_json_value(value))
        when "response.done"
          ResponsesWebSocketEvent.done(ResponsesWebSocketDoneEvent.from_json_value(value))
        else
          item = Crig::Driver.triage(ResponsesClassifier.classify(payload))
          unless item.kind.event?
            return ResponsesWebSocketEvent.unknown(item.unknown.as(Crig::Streaming::UnknownPayload))
          end

          event = item.event.as(ResponsesEvent)
          case event.kind
          in .frame?
            frame = event.frame || raise Crig::ProviderError.response("an OpenAI websocket frame carries no payload")
            if ResponsesFrames.lifecycle_event?(kind)
              # The response object a lifecycle event carries, as the provider
              # sent it (upstream `frame.shift_remove("response")`).
              response = frame.as_h?.try(&.delete("response")) || JSON::Any.new({} of String => JSON::Any)
              ResponsesWebSocketEvent.response(kind, response)
            else
              ResponsesWebSocketEvent.item(frame)
            end
          in .whole?
            ResponsesWebSocketEvent.unknown(
              Crig::Streaming::UnknownPayload.new(event.response || JSON::Any.new(nil))
            )
          in .failure?
            raise Crig::ProviderError.from_provider_body(event.raw || "")
          in .sentinel?
            nil
          end
        end
      end

      def self.websocket_url(base_url : String) : String
        uri = URI.parse(base_url)
        scheme = case uri.scheme
                 when "https" then "wss"
                 when "http"  then "ws"
                 else
                   raise Crig::ProviderError.request("Unsupported base URL scheme for OpenAI websocket mode: #{uri.scheme}")
                 end
        path = "#{uri.path.to_s.rstrip('/')}/responses"
        URI.new(
          scheme: scheme,
          host: uri.host,
          port: uri.port,
          path: path,
          query: uri.query,
        ).to_s
      end
    end
  end
end
