require "json"
require "uri"
require "../wire/mode"
require "../wire/call"
require "../wire/exchange"
require "../wire/opened"
require "../wire/reply"
require "../wire/shared"
require "../streaming/wire_streamed"
require "../model/listing"
require "./cursors"

module Crig
  module Driver
    # An endpoint of one provider: a wire bound to a transport (upstream
    # `driver::Model`, #2538). To share one transport across models, pass the
    # same transport to each.
    class Model(W, T)
      # What to send and how to read the reply.
      getter wire : W
      # How the payload travels.
      getter transport : T

      def initialize(@wire : W, @transport : T)
      end

      # Erase this model to its operation (upstream `Model::erase`): the handle
      # names the wire and runs this same driver, but no longer names the wire's
      # or the transport's type — so models of different wires share one.
      def erase
        DynModel(
          W::Op::Request,
          W::Op::Response,
          ErasedStream(W::Op::Event, W::Op::Response),
        ).new(
          ErasedModel(
            W::Op::Request,
            W::Op::Response,
            ErasedStream(W::Op::Event, W::Op::Response),
          ).new(
            @wire.describe,
            ->(request : W::Op::Request) { call(request) },
            ->(request : W::Op::Request, observation : Crig::Observe::AdapterContext) { call_observed(request, observation) },
            ->(request : W::Op::Request) { erase_stream(stream(request)) },
            ->(request : W::Op::Request, observation : Crig::Observe::AdapterContext) { erase_stream(stream_observed(request, observation)) },
          ),
        )
      end

      # One streamed reply behind the erased handle: its items and its fold,
      # without the wire's parts.
      private def erase_stream(streamed)
        origin = {% if W::Op == Crig::Operation::Completion %}
                   -> { streamed.fold_origin }
                 {% else %}
                   nil
                 {% end %}
        ErasedStream(W::Op::Event, W::Op::Response).new(
          -> { streamed.next_item },
          -> { streamed.finish },
          origin,
        )
      end

      # The wire's provider descriptor name (`"anthropic"`).
      def name : String
        @wire.describe.name
      end

      # The model id the wire addresses, when the operation addresses one.
      def id : String?
        @wire.describe.model
      end

      # What a runtime accounts for about this model.
      def capabilities : Wire::Capabilities
        @wire.describe.capabilities
      end

      # Send `request` and fold the whole reply into the operation's response
      # (upstream `Model::call`): open the reply, read its frames, and fold
      # them. The driver writes the transport's request id, whole document,
      # and route onto the reply exactly once, before the fold sees it.
      def call(request)
        perform(request, routed: false)
      end

      # `call`, with the attempt observed under `observation` (upstream
      # `Model::call_observed`). The context rides the exchange, so an
      # `Observe::ObservingTransport` records the send; the driver closes the
      # attempt with how the call ended.
      def call_observed(request, observation : Crig::Observe::AdapterContext)
        perform(request, routed: false, observation: observation)
      end

      # `stream`, with the attempt observed under `observation` (upstream
      # `Model::stream_observed`). The send is recorded when the reply is first
      # read; the attempt is not closed here, because a streamed reply ends
      # after the driver has returned it.
      def stream_observed(request, observation : Crig::Observe::AdapterContext)
        open_stream(request, observation: observation)
      end

      # `call`, with a failure naming the provider and the request path it was
      # read from (upstream `Model::call_routed`, which listing uses). The path
      # is the reply's own when it opened, else the concrete path the request
      # addressed: an encode or transport failure still says where it happened.
      def call_routed(request)
        perform(request, routed: true)
      end

      # The ending a failure states, in the observation vocabulary.
      def self.ending_for(error : Crig::ProviderError) : Crig::Observe::AdapterEnding
        Crig::Observe::AdapterEnding.error(
          boundary: error.boundary,
          kind: error.kind.code,
          status: error.provider_response_status,
          retryable: error.retryable?,
        )
      end

      private def perform(request, routed : Bool, observation : Crig::Observe::AdapterContext? = nil)
        # Assigned before the reply opens so the failure below can name it.
        path = ""
        call : Wire::Call? = nil
        begin
          descriptor = @wire.describe
          op = W::Op.new
          op.validate(request)
          request = op.prepare(request, @wire)
          call = Wire::Call.new(descriptor, Wire::Mode::Unary)
          fold = op.fold(request, call)
          payload = @wire.encode(request, Wire::Mode::Unary)
          # Only an HTTP payload addresses a path; a local wire's payload *is* the
          # operation's request, and its transport is the runtime.
          path = payload.is_a?(Wire::Encoded) ? request_path(payload.request) : ""
          shared = Wire::Shared(W::Op, W::Op::Event, W::Op::End, W::Op::Fold).new(fold)
          opened = @transport.send(payload, Wire::Exchange.new(Wire::Mode::Unary, observation)).open
          record_request_id(call, opened.request_id)
          shared.request_id = opened.request_id
          shared.document = opened.document
          shared.route = opened.route || ""
          if route = opened.route
            path = route
          end
          # What the reply stated about itself enriches a unary failure, as
          # upstream's `enrich` does: the status it arrived under, its request
          # id and its headers. A failure raised while decoding — a provider's
          # 200 error envelope, a corrupt frame — therefore still reports the
          # reply it answered.
          status = opened.status
          request_id = opened.request_id
          headers = opened.headers
          # Only a completion wire rebuilds a document (upstream's `Serves`
          # bound keeps the reassembler to an operation whose frames add up to
          # one); every other operation's reply carries the transport's.
          reassemble = @wire.reassembler
          begin
            Driver.feed(@wire.decoder, shared, opened.frames, reassemble)
          rescue error : Crig::ProviderError
            raise error
              .with_provider_status(status)
              .with_provider_request_id(request_id)
              .with_response_headers(headers)
          end
          # A whole body is the reply's document; a stream's is what its
          # reassembler rebuilt from the frames (upstream `Reassemble::finish`,
          # which records `null` for a wire that names none).
          raw = opened.document || reassemble.finish
          reply = Wire::Reply.new(
            provider: descriptor.name,
            raw: raw,
            provider_request_id: shared.request_id,
            api: descriptor.api,
          )
          answer = Driver.settle(shared, reply)
          observation.try(&.finish(Crig::Observe::AdapterEnding.decoded))
          answer
        rescue error : Crig::EncodeError
          # A wire that cannot build the request fails it as a request failure;
          # no reply was read, so there is no path to name.
          failure = error.into_provider_error
          observation.try(&.finish(Model.ending_for(failure)))
          raise failure
        rescue error : Crig::ProviderError
          observation.try(&.finish(Model.ending_for(error)))
          record_request_id(call, error.provider_request_id)
          raise routed ? Crig::Model.with_route(error, name, path) : error
        end
      end

      # The transport request id belongs to the call's instrumented span on
      # success and on a rejected reply (upstream `driver::record_request_id`).
      private def record_request_id(call : Wire::Call?, request_id : String?) : Nil
        if request_id && (span = call.try(&.span))
          span.record_field("rig.provider_request_id", request_id)
        end
      end

      # The concrete path a request addressed, without its query.
      private def request_path(request : HTTP::Request) : String
        URI.parse(request.resource).path.presence || ""
      end

      # Open a streamed reply (upstream `Model::stream`): the reply's items as
      # a `Streaming::Streamed`. A request that cannot be encoded fails here;
      # every later failure arrives in-band, as the stream's last item.
      # Nothing is sent until the stream is first read.
      def stream(request)
        open_stream(request)
      end

      private def open_stream(request, observation : Crig::Observe::AdapterContext? = nil)
        descriptor = @wire.describe
        op = W::Op.new
        op.validate(request)
        request = op.prepare(request, @wire)
        call = Wire::Call.new(descriptor, Wire::Mode::Streaming)
        fold = op.fold(request, call)
        payload = @wire.encode(request, Wire::Mode::Streaming)
        shared = Wire::Shared(W::Op, W::Op::Event, W::Op::End, W::Op::Fold).new(fold)
        opening = @transport.send(payload, Wire::Exchange.new(Wire::Mode::Streaming, observation))
        Streaming::WireStreamed.new(
          opening,
          shared,
          @wire.decoder,
          descriptor.name,
          observation,
          @wire.reassembler,
          descriptor.api,
        )
      end

      # The embedding-model conveniences (upstream's `Embeddings` wire is an
      # `EmbeddingModel`, so a vector store indexes a wire-driven model exactly as
      # it indexes a client-backed one). They are the embedding operation's
      # request and response and nothing else, so a completion model that calls
      # one does not compile — the same way `verify` is only a verify model's.
      def embed_texts(texts : Enumerable(String)) : Array(Crig::Embeddings::Embedding)
        call(texts).embeddings
      end

      # One text's embedding.
      def embed_text(text : String) : Crig::Embeddings::Embedding
        embed_texts([text]).first? ||
          raise Crig::Embeddings::EmbeddingError.new("there should be at least one embedding")
      end

      # The reply with the usage the provider reported (upstream's response
      # carries it, unlike the client-backed default which reports none).
      def embed_texts_with_usage(texts : Enumerable(String)) : Crig::Embeddings::EmbeddingResponse
        call(texts)
      end

      # One text's embedding with the reported usage.
      def embed_text_with_usage(text : String) : Crig::Embeddings::EmbeddingResponse
        response = embed_texts_with_usage([text])
        if response.embeddings.empty?
          raise Crig::Embeddings::EmbeddingError.new("embedding provider returned an empty response")
        end
        response
      end

      # What the wire says it accepts: the widest batch and the vector width.
      def max_documents : Int32
        capabilities.max_documents
      end

      # The vector width the wire reports.
      def ndims : Int32
        capabilities.ndims
      end

      # Check that the provider accepts the configured credentials (upstream
      # `Model::verify`): the verify operation's request is empty and its reply
      # is not interpreted, so the status is the answer. A 401 or 403 is the
      # credential's verdict (`ProviderError::InvalidAuthentication`), keeping
      # the reply; every other failure classifies as it does for any other
      # operation.
      #
      # Only a model on a verify wire has an empty request, so calling this
      # elsewhere is a compile error, as upstream's `W: Wire<Op = Verify>`
      # bound is.
      def verify : Nil
        call(nil)
        nil
      rescue error : Crig::ProviderError
        raise Crig::ProviderError.authentication(error)
      end

      # Every model the provider lists, every page followed in order
      # (upstream `Model::list`). Paging stops at a cursor that repeats the one
      # just answered, and after a bounded number of pages. A failed page names
      # the provider and the request path it was read from
      # (`model::listing::with_route`, read through `call_routed`).
      def list : Crig::ModelList
        model = self
        pages = Crig::Driver.follow_cursors(name, "model_listing") do |cursor|
          page = model.call_routed(cursor)
          {page.models, page.next}
        end
        Crig::ModelList.new(pages.flat_map(&.data))
      end
    end
  end
end
