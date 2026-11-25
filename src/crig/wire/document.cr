require "json"

module Crig
  module Wire
    # The reply document a reply's frames rebuild (upstream
    # `wire/document.rs`, v0.44 #2680): a completion wire names one
    # `Reassemble`, the driver hands it each frame **before** the decoder reads
    # it, and records what it finishes with as the reply's `raw`. A streamed
    # reply's document therefore has one owner per wire, and the decoder is not
    # it.
    module Document
      # Rebuilds one reply's provider document from the frames it arrived in.
      #
      # A fresh value per reply: `absorb` sees every frame the driver reads, in
      # arrival order, including one the decoder classifies as unknown or
      # corrupt, and `finish` runs once when the reply ends, fails or is cut
      # short — a reply that did not end yields the document so far.
      #
      # `FrameT` is the wire's own frame type: the driver only ever hands a
      # reassembler frames of the wire that named it.
      module Reassemble(FrameT)
        # Absorb one frame of the reply.
        abstract def absorb(frame : FrameT) : Nil

        # The document the absorbed frames add up to. A `null` document records
        # none.
        abstract def finish : JSON::Any
      end

      # The reassembler of a wire whose reply carries no document beyond the
      # transport's own: it records nothing, so a streamed reply from such a wire
      # states `raw` as `null` and the transport's whole-body document is the only
      # one there is. Every operation but a completion names this one.
      #
      # Upstream allows it for a completion only where the decoders write `raw`
      # themselves (`Emit = Free`); Crystal has no such bound, so a completion
      # wire that has not built its document yet names this one and its
      # streamed-parity cells stay `missing` (`plans/v44.md` Phase 5).
      class Unreassembled(FrameT)
        include Reassemble(FrameT)

        def absorb(frame : FrameT) : Nil
        end

        def finish : JSON::Any
          JSON::Any.new(nil)
        end
      end

      # A completion wire's reassembler (upstream `Wire::Reassembler`, kept honest
      # by `Serves`): an `abstract def`, so a wire that includes this module fails
      # to compile until it names one, and the walk in
      # `spec/crig/wire/document_spec.cr` keeps a new completion wire from
      # skipping the include entirely.
      module Reassembling(FrameT)
        abstract def reassembler : Reassemble(FrameT)
      end
    end
  end
end
