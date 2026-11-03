require "../wire"
require "../wire/decoder"
require "../wire/flow"
require "../wire/out"
require "../wire/wire"
require "./verify"

module Crig
  module Operation
    # Accepts any body, including an empty one, after the driver has validated
    # the status (upstream `operation::VerifyDecoder`, #2538). A status-only
    # check must not interpret what the endpoint answers, so every frame is a
    # known event and EOF ends the reply: a 2xx with no body still verifies,
    # because the status already said yes.
    class VerifyDecoder < Crig::Wire::Decoder(
      Verify,
      Nil,
      Crig::HttpClient::WireFrame,
      Crig::Wire::Out(Verify, Crig::Wire::Infallible, Verified, Whole(Verify)),
    )
      def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Nil)
        Crig::Wire::WireEvent(Nil).known(nil)
      end

      def decode(
        event : Nil,
        writer : Crig::Wire::Out(Verify, Crig::Wire::Infallible, Verified, Whole(Verify)),
      ) : Crig::Wire::Flow
        writer.end(Verified.new)
      end

      def eof(
        writer : Crig::Wire::Out(Verify, Crig::Wire::Infallible, Verified, Whole(Verify)),
      ) : Crig::Wire::Flow
        writer.end(Verified.new)
      end
    end
  end
end
