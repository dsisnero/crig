module Crig
  module Wire
    # A provider endpoint: plain data that encodes requests and names a
    # decoder for each reply (upstream `wire::Wire`, #2538). Implementations
    # hold no transport and no future, so a host can store one in config.
    #
    # Crystal has no traits, so a wire is a structural contract: it declares
    # `alias Op` (the operation) and, for an HTTP wire, `alias Frame` and
    # `alias Payload`, and responds to:
    #
    # - `describe` — the `Descriptor` the wire reports about itself;
    # - `encode(request, mode)` — the `Payload` to send; pure, and a request
    #   that cannot be built is an encode error;
    # - `decoder` — a fresh `Decoder` for one reply.
    #
    # A wire never touches a socket. Include this marker to declare the
    # intent.
    module Wire
      # The document this wire's frames rebuild (upstream `Wire::Reassembler`):
      # a wire whose operation has one names it — every completion wire does
      # (`Crig::Wire::Document::Reassembling`, and the walk in
      # `spec/crig/wire/document_spec.cr`); every other operation's reply
      # carries the transport's document and nothing is rebuilt.
      def reassembler : Crig::Wire::Document::Reassemble
        Crig::Wire::Document::Unreassembled.new
      end
    end
  end
end
