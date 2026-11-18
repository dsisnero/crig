require "json"
require "http/headers"

module Crig
  module Wire
    # One reply a transport opened (upstream `driver::Opened`, #2538): its
    # frames, in order, and the facts the transport owns. A transport failure
    # is the opening's failure, not a frame.
    class Opened(Frame)
      # The reply's frames, in order.
      getter frames : Enumerable(Frame)
      # The provider's transport request id, when the reply carried one.
      getter request_id : String?
      # The reply's HTTP status, which enriches its unary failure.
      getter status : Int32?
      # The reply's headers, which enrich its unary failure.
      getter headers : HTTP::Headers?
      # The concrete request path.
      getter route : String?
      # The whole reply as one document: a response's `raw` when the decoder
      # records none.
      getter document : JSON::Any?

      def initialize(
        @frames : Enumerable(Frame),
        @request_id : String? = nil,
        @status : Int32? = nil,
        @headers : HTTP::Headers? = nil,
        @route : String? = nil,
        @document : JSON::Any? = nil,
      )
      end

      # The provider's transport request id, when the reply carried one. An
      # empty id is no id.
      def with_request_id(request_id : String?) : self
        id = request_id
        id = nil if id && id.empty?
        copy(request_id: id)
      end

      # The reply's HTTP status and headers.
      def with_http(status : Int32, headers : HTTP::Headers) : self
        copy(status: status, headers: headers)
      end

      # The concrete request path.
      def with_route(route : String) : self
        copy(route: route)
      end

      # The whole reply as one document.
      def with_document(document : JSON::Any) : self
        copy(document: document)
      end

      # The same reply with its frames replaced, every fact kept: what a
      # transport that wraps another uses to watch or rewrite a reply in flight.
      # A fact the inner transport stated therefore cannot be lost by rebuilding
      # the reply, which is what a hand-written constructor has to remember six
      # times over.
      #
      # Upstream's `map_frames` takes the mapping closure, because a Rust stream
      # is a boxed future; the port's frames are an `Enumerable` the caller
      # already builds lazily (`Projected`, `Observed`), so the mapping happens
      # at the call site and this keeps the half that matters: the facts.
      def with_frames(frames : Enumerable(Frame)) : self
        Opened(Frame).new(
          frames,
          request_id: @request_id,
          status: @status,
          headers: @headers,
          route: @route,
          document: @document,
        )
      end

      private def copy(
        frames : Enumerable(Frame) = @frames,
        request_id : String? = @request_id,
        status : Int32? = @status,
        headers : HTTP::Headers? = @headers,
        route : String? = @route,
        document : JSON::Any? = @document,
      ) : self
        Opened(Frame).new(frames, request_id, status, headers, route, document)
      end
    end

    # One reply, opened when first polled (upstream `driver::Opening`, #2538).
    # Nothing is sent until the opening is first read.
    class Opening(Frame)
      def initialize(@open : Proc(Opened(Frame)))
      end

      # A reply that is already open.
      def self.ready(opened : Opened(Frame)) : Opening(Frame)
        new(-> { opened })
      end

      # A reply that failed to open with `error`.
      def self.failed(error : Exception) : Opening(Frame)
        new(-> { raise error })
      end

      # Read the reply, opening it on the first call.
      def open : Opened(Frame)
        @open.call
      end
    end
  end
end
