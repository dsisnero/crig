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

        def as_completion_response : CompletionResponsePayload?
          CompletionResponsePayload.from_json(@response.to_json)
        rescue
          nil
        end
      end

      enum ResponsesWebSocketEventKind
        Response
        Item
        Error
        Done
      end

      struct ResponsesWebSocketEvent
        getter kind : ResponsesWebSocketEventKind
        getter response : ResponseChunk?
        getter item : ItemChunk?
        getter error : ResponsesWebSocketErrorEvent?
        getter done : ResponsesWebSocketDoneEvent?

        def initialize(
          @kind : ResponsesWebSocketEventKind,
          @response : ResponseChunk? = nil,
          @item : ItemChunk? = nil,
          @error : ResponsesWebSocketErrorEvent? = nil,
          @done : ResponsesWebSocketDoneEvent? = nil,
        )
        end

        def self.response(chunk : ResponseChunk) : self
          new(ResponsesWebSocketEventKind::Response, response: chunk)
        end

        def self.item(chunk : ItemChunk) : self
          new(ResponsesWebSocketEventKind::Item, item: chunk)
        end

        def self.error(event : ResponsesWebSocketErrorEvent) : self
          new(ResponsesWebSocketEventKind::Error, error: event)
        end

        def self.done(event : ResponsesWebSocketDoneEvent) : self
          new(ResponsesWebSocketEventKind::Done, done: event)
        end

        def response_id : String?
          @response.try(&.response.id) || @done.try(&.response_id)
        end

        def terminal? : Bool
          case @kind
          when .done?, .error?
            true
          when .response?
            response = @response
            return false unless response
            response.kind.response_completed? || response.kind.response_failed? || response.kind.response_incomplete?
          else
            false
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
          request = @model.build_request(completion_request)
            .for_websocket_turn(@previous_response_id)
          payload = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "type", "response.create"
              request.to_json_value.as_h.each do |entry|
                json.field entry[0] { entry[1].to_json(json) }
              end
              if generate = options.generate
                json.field "generate", generate
              end
            end
          end
          Crig::Providers::Internal.trace_json(
            Crig::Providers::Internal::LogTarget::Completions,
            "OpenAI websocket request",
            payload,
          )
          @connection.send(payload.to_json)
          @in_flight = true
        end

        def next_event : ResponsesWebSocketEvent
          ensure_open
          raise Crig::ProviderError.provider("No OpenAI websocket response is currently in flight on this session") unless @in_flight
          loop do
            payload = receive_payload
            event = Crig::Providers::OpenAI.parse_server_event(payload)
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
          wait_for_completed_response.id
        end

        def completion(completion_request : Crig::Completion::Request::CompletionRequest)
          send(completion_request)
          wait_for_completed_response.to_completion_response
        end

        def wait_for_completed_response : CompletionResponsePayload
          loop do
            event = next_event
            case event.kind
            when .response?
              chunk = event.response
              next unless chunk
              # Only a terminal chunk answers the turn; a created or in-progress
              # one is the turn starting.
              next unless chunk.kind.response_completed? || chunk.kind.response_failed? ||
                          chunk.kind.response_incomplete?

              return Crig::Providers::OpenAI.terminal_response_result(chunk.response)
            when .done?
              done = event.done
              response = done.try(&.as_completion_response)
              return response if response
              raise Crig::ProviderError.provider("OpenAI websocket turn ended before a terminal response body was available")
            when .error?
              error = event.error
              raise Crig::ProviderError.from_provider_body(error.to_s) if error
              raise Crig::ProviderError.provider("OpenAI websocket turn ended with an empty websocket error payload")
            else
            end
          end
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
            if response.kind.response_completed?
              @previous_response_id = response.response.id
              @pending_done_response_id = response.response.id
              @in_flight = false
            elsif response.kind.response_failed? || response.kind.response_incomplete?
              @previous_response_id = nil
              @pending_done_response_id = response.response.id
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

      def self.terminal_response_result(response : CompletionResponsePayload) : CompletionResponsePayload
        case response.status
        when .completed?
          response
        when .failed?
          error = response.error
          message = error ? (error.code.empty? ? error.message : "#{error.code}: #{error.message}") : "OpenAI websocket returned a failed response"
          raise Crig::ProviderError.provider(message)
        when .incomplete?
          reason = response.incomplete_details.try(&.reason) || "unknown reason"
          raise Crig::ProviderError.response("OpenAI websocket response was incomplete: #{reason}")
        else
          raise Crig::ProviderError.provider("OpenAI websocket response ended with status #{response.status}")
        end
      end

      def self.known_streaming_event?(kind : String) : Bool
        {
          "response.created",
          "response.in_progress",
          "response.completed",
          "response.failed",
          "response.incomplete",
          "response.output_item.added",
          "response.output_item.done",
          "response.content_part.added",
          "response.content_part.done",
          "response.output_text.delta",
          "response.output_text.done",
          "response.refusal.delta",
          "response.refusal.done",
          "response.function_call_arguments.delta",
          "response.function_call_arguments.done",
          "response.reasoning_summary_part.added",
          "response.reasoning_summary_part.done",
          "response.reasoning_summary_text.delta",
          "response.reasoning_summary_text.done",
        }.includes?(kind)
      end

      # ameba:disable Naming/PredicateName
      def self.is_known_streaming_event(kind : String) : Bool
        known_streaming_event?(kind)
      end

      # ameba:enable Naming/PredicateName

      def self.parse_server_event(payload : String) : ResponsesWebSocketEvent?
        value = JSON.parse(payload)
        kind = value["type"].as_s
        case kind
        when "error"
          ResponsesWebSocketEvent.error(ResponsesWebSocketErrorEvent.from_json_value(value))
        when "response.done"
          ResponsesWebSocketEvent.done(ResponsesWebSocketDoneEvent.from_json_value(value))
        else
          return unless known_streaming_event?(kind)
          chunk = if value["response"]?
                    StreamingResponseChunk.new(ResponseChunk.from_json(payload))
                  else
                    StreamingDeltaChunk.new(ItemChunk.from_json_value(value))
                  end
          case chunk
          when StreamingResponseChunk
            ResponsesWebSocketEvent.response(chunk.chunk)
          when StreamingDeltaChunk
            ResponsesWebSocketEvent.item(chunk.chunk)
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
