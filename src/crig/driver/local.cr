require "../wire/wire"
require "../wire/descriptor"
require "../wire/capabilities"
require "../wire/mode"
require "../wire/operation"
require "../operation/embedding"
require "../operation/rerank"
require "../operation/transcription"
require "../operation/image_generation"
require "../operation/image_embedding"
require "../operation/audio_generation"
require "../operation/model_listing"
require "../operation/verify"
require "../operation/context_cache"
require "./steps"
require "./step"

module Crig
  module Driver
    # The pass-through wire (upstream `driver::local::Local`, #2538): the payload
    # is the request, each frame is one `Step` of the reply, and the transport is
    # the runtime itself — what a local runtime or an in-process model speaks.
    #
    # **One class per operation, and why.** Upstream writes it once as
    # `Local<Op>`, bounded `Op: Operation<Emit = Free>` — an operation whose events
    # the runtime builds, which is why a completion has no local wire (its events
    # come only from a writer's part handles). Crystal resolves an operation's
    # parts through a type parameter, so this class holds the whole behavior, but a
    # wire is reached through `W::Op` and a generic cannot alias its own parameter.
    # An operation therefore states a subclass — the four lines a host writes:
    #
    # ```
    # class LocalEmbedding < Crig::Driver::Local(Crig::Operation::Embedding)
    #   alias Op = Crig::Operation::Embedding
    # end
    # ```
    #
    # The in-tree free-emit operations below are generated the same way. A
    # completion is deliberately not among them: `Local(Crig::Operation::Completion)`
    # is a wire no runtime can answer meaningfully, and upstream refuses it at the
    # type level.
    class Local(Operation)
      include Crig::Wire::Wire

      # A local reply carries no provider document beyond what the runtime
      # states, so nothing is rebuilt (upstream `Unreassembled`, which serves
      # exactly the `Free` operations this wire speaks for).
      def reassembler : Crig::Wire::Document::Reassemble(Step(Operation, Operation::Event, Operation::End))
        Crig::Wire::Document::Unreassembled(Step(Operation, Operation::Event, Operation::End)).new
      end

      # The name the wire is recorded and reported under.
      getter name : String
      # The model id this wire addresses, when it addresses one.
      getter id : String?
      # What a runtime accounts for, such as an embedding width.
      getter capabilities : Crig::Wire::Capabilities

      def initialize(
        @name : String,
        @id : String? = nil,
        @capabilities : Crig::Wire::Capabilities = Crig::Wire::Capabilities.new,
      )
      end

      # A copy with what the runtime accounts for (upstream consumes the wire and
      # returns it; `dup` states the same value semantics and keeps the operation
      # the subclass names).
      def with_capabilities(capabilities : Crig::Wire::Capabilities) : self
        copy = dup
        copy.set_capabilities(capabilities)
        copy
      end

      # A copy addressing the model id `id` (upstream `Local::with_id`).
      def with_id(id : String) : self
        copy = dup
        copy.set_id(id)
        copy
      end

      # What this wire says about itself (upstream `Wire::describe` for `Local`):
      # its name, the model it addresses, and its capabilities.
      def describe : Crig::Wire::Descriptor
        Crig::Wire::Descriptor.new(@name)
          .model(@id)
          .capabilities(@capabilities)
      end

      # The payload *is* the request: a local runtime speaks the operation's own
      # request, so the mode decides nothing here (upstream `encode` ignores it).
      def encode(request : Operation::Request, _mode : Crig::Wire::Mode) : Operation::Request
        request
      end

      # A fresh decoder: every step of one reply, written as it is. The parts are
      # named here because a `Decoder`'s superclass clause cannot look them up
      # through the operation.
      def decoder
        Steps(Operation, Operation::Event, Operation::End, Operation::Fold).new
      end

      protected def set_capabilities(capabilities : Crig::Wire::Capabilities) : Nil
        @capabilities = capabilities
      end

      protected def set_id(id : String?) : Nil
        @id = id
      end
    end

    # The in-tree operations a runtime can speak through a local wire: the ones
    # whose events it builds itself (`Wire::Infallible`, upstream's
    # `Emit = Free`). Each is the four lines documented on `Local`, written by the
    # macro below so the repetition upstream states as one type parameter is
    # mechanical here. A host's own operation — upstream's driver test uses a
    # `Guarded` one — is the same subclass stated by hand.
    #
    # A completion is deliberately absent: its events come only from a writer's
    # part handles, and upstream refuses it at the type level
    # (`Op: Operation<Emit = Free>`).
    macro local_wire(operation)
      # The local wire for `Crig::Operation::{{ operation }}`.
      class {{ "Local#{operation}".id }} < Crig::Driver::Local(Crig::Operation::{{ operation }})
        alias Op = Crig::Operation::{{ operation }}
      end
    end

    local_wire Embedding
    local_wire Rerank
    local_wire Transcription
    local_wire ImageGeneration
    local_wire ImageEmbedding
    local_wire AudioGeneration
    local_wire ModelListing
    local_wire Verify
    local_wire ContextCache
  end
end
