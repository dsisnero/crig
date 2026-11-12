require "http/client"
require "uri"
require "../http_client"
require "../observe/observation_sink"

module Crig
  module Wire
    # A request body: bytes, or a multipart form for the upload endpoints
    # (upstream #2613, #2546). `inspect` prints the body's shape and size,
    # never its bytes: a request body carries prompts, documents and uploaded
    # files.
    struct Body
      enum Kind
        Bytes
        Multipart
      end

      getter kind : Kind
      getter bytes : Bytes?
      getter multipart : HttpClient::MultipartForm?

      def initialize(@kind : Kind, @bytes : Bytes? = nil, @multipart : HttpClient::MultipartForm? = nil)
      end

      def self.new(bytes : Bytes) : self
        new(Kind::Bytes, bytes: bytes)
      end

      def self.multipart(form : HttpClient::MultipartForm) : self
        new(Kind::Multipart, multipart: form)
      end

      # An empty body, for a `GET`.
      def self.empty : self
        new(Kind::Bytes, bytes: Bytes.empty)
      end

      # Whether the body is bytes (an empty body included).
      def bytes? : Bool
        @kind.bytes?
      end

      # Whether the body is a multipart form.
      def multipart? : Bool
        @kind.multipart?
      end

      def inspect(io : IO) : Nil
        case @kind
        in .bytes?
          io << "Bytes(" << (@bytes || Bytes.empty).size << " bytes)"
        in .multipart?
          io << "Multipart"
        end
      end

      def to_s(io : IO) : Nil
        inspect(io)
      end
    end

    # The request a wire sends, and how its reply is framed (upstream #2613,
    # #2546). Data only: built by a wire's `encode` from the wire and the
    # request, and read by the driver. Rendering shows request method and URI
    # path, not scheme, authority, query, header values or bodies. Paths are
    # not scrubbed: callers must still avoid placing sensitive data in them.
    struct Encoded
      getter request : HTTP::Request
      getter framing : HttpClient::Framing
      # The reply header carrying the provider's transport request id, when the
      # provider reports one. `nil` is "does not report one", never an error.
      getter request_id_header : String?
      # Whether a streamed reply may omit `Content-Type`.
      getter? relaxed_content_type : Bool
      # Stable endpoint template for observation grouping. `nil` uses the
      # concrete request path.
      getter route : String?
      getter body : Body
      # Reads observation facts off each framed reply payload before
      # normalization discards them; `nil` projects nothing (upstream
      # `Encoded::project`).
      getter projection : Proc(Bytes, Crig::Observe::ObservationSink, Nil)?
      # Whether a frame carries only analysis metadata: it still decodes, but
      # does not advance observation's frame positions (upstream
      # `Encoded::analysis_only`).
      getter analysis_only : Proc(HttpClient::WireFrame, Bool)?

      def initialize(
        @request : HTTP::Request,
        @framing : HttpClient::Framing,
        @request_id_header : String? = nil,
        @relaxed_content_type : Bool = false,
        @route : String? = nil,
        @body : Body = Body.empty,
        @projection : Proc(Bytes, Crig::Observe::ObservationSink, Nil)? = nil,
        @analysis_only : Proc(HttpClient::WireFrame, Bool)? = nil,
      )
      end

      # Name the reply header carrying the provider's transport request id.
      def with_request_id_header(header : String?) : self
        copy(request_id_header: header)
      end

      # Accept a streamed reply that names no content type.
      def with_relaxed_content_type : self
        copy(relaxed_content_type: true)
      end

      # Name the endpoint template observation groups attempts under.
      def with_route(route : String?) : self
        copy(route: route)
      end

      # The same request with `bytes` as its body, every other fact unchanged
      # (upstream `client/gemini_caching.rs`'s `with_body`, which a caching
      # transport uses to send a body it rewrote). A request's target, framing
      # and observation hooks belong to the wire that built it, so only the
      # body moves.
      def with_bytes(bytes : Bytes) : self
        copy(body: Body.new(bytes))
      end

      # Read observation facts off each framed reply payload through
      # `projection` (upstream `with_projection`).
      def with_projection(projection : Proc(Bytes, Crig::Observe::ObservationSink, Nil)) : self
        copy(projection: projection)
      end

      # Exempt frames `analysis_only` accepts from observation's frame
      # positions (upstream `with_analysis_only`).
      def with_analysis_only(analysis_only : Proc(HttpClient::WireFrame, Bool)) : self
        copy(analysis_only: analysis_only)
      end

      def inspect(io : IO) : Nil
        io << "Encoded("
        io << @request.method << ' ' << path
        io << ", " << @framing
        io << ", request_id_header: " << @request_id_header.inspect
        io << ", relaxed_content_type: " << @relaxed_content_type
        io << ", route: " << @route.inspect
        io << ')'
      end

      def to_s(io : IO) : Nil
        inspect(io)
      end

      private def copy(
        request : HTTP::Request = @request,
        framing : HttpClient::Framing = @framing,
        request_id_header : String? = @request_id_header,
        relaxed_content_type : Bool = @relaxed_content_type,
        route : String? = @route,
        body : Body = @body,
        projection : Proc(Bytes, Crig::Observe::ObservationSink, Nil)? = @projection,
        analysis_only : Proc(HttpClient::WireFrame, Bool)? = @analysis_only,
      ) : self
        Encoded.new(
          request,
          framing,
          request_id_header,
          relaxed_content_type,
          route,
          body,
          projection,
          analysis_only,
        )
      end

      # The URI path component, without scheme, authority or query.
      private def path : String
        URI.parse(@request.resource).path.presence || "/"
      end
    end
  end
end
