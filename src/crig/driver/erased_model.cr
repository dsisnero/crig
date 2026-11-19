require "../streaming/streamed"
require "./model"

module Crig
  module Driver
    # A reply with its wire's parts erased (upstream's `Streamed<Op>`, which
    # resolves `Op::Event`/`Op::End`/`Op::Fold` for free): only the item type and
    # the operation's answer survive, because those are all a consumer of an
    # erased model sees.
    abstract class ErasedStream(E, Response)
      # The next item of the reply, or nil once it ended.
      abstract def next_item : Crig::Streaming::Item(E)?

      # Read the rest and fold it into the operation's answer.
      abstract def finish : Response
    end

    # The erased handle over one concrete reply.
    class StreamedAdapter(Op, E, EndT, F, Response) < ErasedStream(E, Response)
      def initialize(@streamed : Crig::Streaming::Streamed(Op, E, EndT, F))
      end

      def next_item : Crig::Streaming::Item(E)?
        @streamed.next_item
      end

      def finish : Response
        @streamed.finish.as(Response)
      end

      # The reply this handle wraps, for a spec that needs to look closer.
      def streamed : Crig::Streaming::Streamed(Op, E, EndT, F)
        @streamed
      end
    end

    # The calls an erased model answers (upstream's `ErasedModel`, which is
    # object-safe so `DynModel` can hold one). The parts are threaded
    # explicitly: Crystal resolves no associated types in a signature.
    abstract class ErasedModel(Request, Response, Stream)
      abstract def describe : Crig::Wire::Descriptor
      abstract def call(request : Request) : Response
      abstract def call_observed(request : Request, observation : Crig::Observe::AdapterContext) : Response
      abstract def stream(request : Request) : Stream
      abstract def stream_observed(request : Request, observation : Crig::Observe::AdapterContext) : Stream
    end

    # One concrete model behind the erased interface: every call runs the same
    # driver the model runs, so spans, request ids, the fold and error
    # enrichment are unchanged.
    class ModelErased(W, T, Request, Response, Stream) < ErasedModel(Request, Response, Stream)
      def initialize(@model : Model(W, T))
      end

      def describe : Crig::Wire::Descriptor
        @model.wire.describe
      end

      def call(request : Request) : Response
        @model.call(request)
      end

      def call_observed(request : Request, observation : Crig::Observe::AdapterContext) : Response
        @model.call_observed(request, observation)
      end

      def stream(request : Request) : Stream
        erased(@model.stream(request))
      end

      def stream_observed(request : Request, observation : Crig::Observe::AdapterContext) : Stream
        erased(@model.stream_observed(request, observation))
      end

      private def erased(streamed) : Stream
        StreamedAdapter(W::Op, W::Op::Event, W::Op::End, W::Op::Fold, W::Op::Response).new(streamed).as(Stream)
      end
    end
  end
end
