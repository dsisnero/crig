require "http/web_socket"

module Crig
  module Providers
    module OpenAI
      # A websocket the Responses session drives (upstream
      # `rig_http::ws_client::WebSocketConnection`): the session registers for the
      # peer's messages and its close frame, runs the connection, writes text
      # frames to it, and closes it.
      #
      # It is an interface rather than `HTTP::WebSocket` so a peer can be
      # scripted — which is what makes the session's own turn logic testable
      # without a socket, TLS or a running server (`spec/support/websocket_script.cr`).
      module WebSocketConnection
        # The peer's messages, in order.
        abstract def on_message(&block : String ->) : Nil

        # The peer's close frame: its status code and its reason.
        abstract def on_close(&block : Int32, String ->) : Nil

        # Read until the peer closes, delivering each message as it arrives.
        abstract def run : Nil

        # Write one text frame.
        abstract def send(message : String) : Nil

        # Close the connection.
        abstract def close : Nil
      end

      # An `HTTP::WebSocket` as a connection: the live path.
      class HttpWebSocketConnection
        include WebSocketConnection

        def initialize(@socket : HTTP::WebSocket)
        end

        def on_message(&block : String ->) : Nil
          @socket.on_message { |message| block.call(message) }
        end

        def on_close(&block : Int32, String ->) : Nil
          @socket.on_close { |code, reason| block.call(code.value, reason) }
        end

        def run : Nil
          @socket.run
        end

        def send(message : String) : Nil
          @socket.send(message)
        end

        def close : Nil
          @socket.close
        end
      end
    end
  end
end
