module Crig
  module Wire
    # Sends a wire's payloads and delivers its replies' frames (upstream
    # `driver::Transport`, #2538). HTTP clients are transports for every wire
    # that encodes `Encoded` requests and reads `WireFrame`s; a local runtime,
    # a proxy, or a mock is a transport for the wires it serves.
    #
    # Crystal has no traits, so a transport is a structural contract: it
    # responds to `send(payload, exchange)` and returns an `Opening` for the
    # wire's frame type. Nothing is sent until the opening is first read.
    # Include this marker to declare the intent.
    module Transport
    end
  end
end
