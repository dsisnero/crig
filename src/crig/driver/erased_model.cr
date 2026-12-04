require "../streaming/relayed"
require "../streaming/streamed"
require "./model"

module Crig
  module Driver
    # A reply with its wire's parts erased (upstream's `Streamed<Op>`, which
    # resolves `Op::Event`/`Op::End`/`Op::Fold` for free): only the item type and
    # the operation's answer survive, because those are all a consumer of an
    # erased model sees.
    class ErasedStream(E, Response)
      def initialize(
        @puller : Proc(Crig::Streaming::Item(E)?),
        @folder : Proc(Response),
        @origin : Proc(Crig::Completion::Origin)? = nil,
      )
      end

      # The next item of the reply, or nil once it ended.
      def next_item : Crig::Streaming::Item(E)?
        @puller.call
      end

      # Read the rest and fold it into the operation's answer.
      def finish : Response
        @folder.call
      end

      # Who a completion's reply is from, when this reply states one: the bus
      # sends it before the reply's first item.
      def origin : Crig::Completion::Origin?
        @origin.try(&.call)
      end
    end

    # The calls an erased model answers (upstream's object-safe `ErasedModel`),
    # as one box of procs: the wire's descriptor, the four calls, and the reply
    # as a bus carries it.
    #
    # A box of calls rather than an abstract class with one subclass per wire,
    # because **virtual dispatch over this compiler's generic stream and model
    # types crashes its codegen** (`BUG: ... has no type`) depending on which
    # instantiations a program happens to contain — including the erased model's
    # own unary call. A box has no dispatch to get wrong, and it is what a bus
    # holds anyway; nothing a consumer reads changes.
    class ErasedModel(Request, Response, Stream)
      def initialize(
        @descriptor : Crig::Wire::Descriptor,
        @caller : Proc(Request, Response),
        @caller_observed : Proc(Request, Crig::Observe::AdapterContext, Response),
        @streamer : Proc(Request, Stream),
        @streamer_observed : Proc(Request, Crig::Observe::AdapterContext, Stream),
      )
      end

      # What the wire advertises: name, model, capabilities.
      def describe : Crig::Wire::Descriptor
        @descriptor
      end

      def call(request : Request) : Response
        @caller.call(request)
      end

      def call_observed(request : Request, observation : Crig::Observe::AdapterContext) : Response
        @caller_observed.call(request, observation)
      end

      def stream(request : Request) : Stream
        @streamer.call(request)
      end

      def stream_observed(request : Request, observation : Crig::Observe::AdapterContext) : Stream
        @streamer_observed.call(request, observation)
      end
    end
  end
end
