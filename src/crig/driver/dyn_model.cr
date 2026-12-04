require "./erased_model"
require "../streaming/relayed_iterator"

module Crig
  module Driver
    # A model of one operation with its wire and transport erased (upstream
    # `driver::DynModel`, #2538). Every wire of one operation erases to the same
    # type, so a consumer can hold models of different providers in one
    # collection; every call runs the driver the concrete model runs.
    #
    # Build one with `Model#erase`.
    class DynModel(Request, Response, Stream)
      @inner : ErasedModel(Request, Response, Stream)

      def initialize(@inner : ErasedModel(Request, Response, Stream))
      end

      # The wire's provider descriptor name (`"anthropic"`).
      def name : String
        @inner.describe.name
      end

      # The model id the wire addresses, when the operation addresses one.
      def id : String?
        @inner.describe.model
      end

      # What a runtime accounts for about this model.
      def capabilities : Crig::Wire::Capabilities
        @inner.describe.capabilities
      end

      # Send `request` and fold the whole reply into the operation's answer.
      def call(request : Request) : Response
        @inner.call(request)
      end

      # `call`, with the attempt observed under `observation` (upstream
      # `DynModel::call_observed`): the same exchange slot the concrete model
      # uses, so the facts land in the observation log either way.
      def call_observed(request : Request, observation : Crig::Observe::AdapterContext) : Response
        @inner.call_observed(request, observation)
      end

      # Open a streamed reply.
      def stream(request : Request) : Stream
        @inner.stream(request)
      end

      # `stream`, with the attempt observed under `observation`.
      def stream_observed(request : Request, observation : Crig::Observe::AdapterContext) : Stream
        @inner.stream_observed(request, observation)
      end

      # The reply as a bus carries it (upstream `Streamed::into_relay`): its
      # items, then the response it folds into.
      #
      # Relaying is a completion's — the bus carries completion events and a
      # completion response — so this is only ever used on a completion handle,
      # where the erased reply's parts are those of a completion.
      def relay(request : Request) : Iterator(Crig::Streaming::Relayed)
        relaying(@inner.stream(request))
      end

      # `relay`, with the attempt observed under `observation`.
      def relay_observed(
        request : Request,
        observation : Crig::Observe::AdapterContext,
      ) : Iterator(Crig::Streaming::Relayed)
        relaying(@inner.stream_observed(request, observation))
      end

      private def relaying(stream : Stream) : Iterator(Crig::Streaming::Relayed)
        describe = @inner.describe
        origin = stream.origin || Crig::Completion::Origin.new(
          describe.api || describe.name, describe.name, describe.model || "")
        Crig::Streaming::RelayedIterator.new(
          origin,
          -> { stream.next_item },
          -> { stream.finish.as(Crig::Completion::CompletionResponse(JSON::Any)) },
        )
      end

      # `name` and `id` only: an erased model never logs the wire or transport it
      # hides.
      def inspect(io : IO) : Nil
        io << "DynModel(name: " << name << ", id: " << id.inspect << ')'
      end
    end
  end
end
