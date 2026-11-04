require "../wire"
require "./flow"
require "../provider_error"

module Crig
  module Wire
    # Synchronous state machine for one reply (upstream `wire::Decoder`,
    # #2538). It classifies frames and decodes known events into the reply's
    # writer, without transport access and without being told how the reply
    # arrives.
    #
    # `Op` is the operation, `E` the decoder's typed event, `Frame` a unit a
    # transport delivers, and `OutT` the writer it decodes into.
    abstract class Decoder(Op, E, Frame, OutT)
      # Decode and classify one frame. A JSON wire MUST delegate to a
      # classifier in `Providers::Internal::Wire`, so the decode-then-validate
      # policy is not re-derived per provider.
      abstract def classify(frame : Frame) : WireEvent(E)

      # Write one `Known` event into the reply. An error ends the reply with
      # it.
      abstract def decode(event : E, writer : OutT) : Flow

      # The frames ran out without an end. A decoder that already saw the
      # provider's end, in a form the provider sends before its last frame,
      # ends the reply here; otherwise the reply is truncated
      # (`Crig::ProviderError.truncated`, upstream `ProviderError::Truncated`).
      def eof(writer : OutT) : Flow
        raise Crig::ProviderError.truncated
      end
    end
  end
end
